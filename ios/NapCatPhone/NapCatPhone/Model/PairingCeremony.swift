import CryptoKit
import Foundation
import NapCatWire
import Observation

/// The phone's half of the pairing ceremony (F4 slice S-PAIR-B, #161;
/// pairing v2, #356). Design: design/remote-approvals.md, "Slice S-PAIR"
/// and "Pairing v2 on the phone".
///
/// The Mac shows a single-use code (`napcat-pair-v2:`, a 256-bit nonce and
/// the Mac's own key for this pairing) for five minutes; the phone scans it
/// ONCE and:
///
/// 1. reads it strictly (`ScannedPairing`: `PairingV2.readPayload`, then the
///    Mac key checked as a point on the curve, `PinnedMacKey`): any other
///    text, the earlier version's code included, is refused, nothing is
///    made, and the ceremony is over;
/// 2. makes a new key, PROVISIONAL (S-PAIR amendment 3), its item pinning
///    the scanned Mac key: the committed key, if there is one, keeps
///    signing until the owner's confirm. A new key equal to the Mac key is
///    refused;
/// 3. asks for the ceremony's one biometric match, which signs the proof
///    over the nonce and both keys;
/// 4. writes ONE pairing response (`PairingResponse`) through the seam: the
///    confirmation is the HMAC keyed by the nonce over both keys;
/// 5. shows the code over both keys (`KeyFingerprint`) and waits ("Waiting
///    — confirm the code on your Mac"): never "Paired" before the owner's
///    confirm here;
/// 6. on the owner's confirm that both devices show the same code, commits
///    the key, once its item is read back pinning the Mac key the code was
///    computed over. A cancel, a timeout or any failure discards the
///    provisional key and leaves the committed one as it was.
///
/// The nonce lives in one call's locals (inside the `ScannedPairing` that
/// `scanned` holds) and is never stored, logged or written. A response
/// already saved for the code fails the ceremony:
/// nothing of it is adopted or shown. The window is five minutes from the
/// scan (the Mac's own window ends no later, and burns the nonce).
///
/// No scan is taken while the match cannot happen (no biometrics enrolled,
/// locked out, or none at all): the ceremony stays at its start, makes and
/// asks for nothing, and the screen says why (`biometry`), so a phone with
/// no Face ID never reaches a match it cannot pass.
///
/// Identifiable by the object itself (#178): Settings' pairing sheet is
/// presented by its ceremony, so each new ceremony opens it afresh.
@MainActor
@Observable
final class PairingCeremony: Identifiable {
    enum Phase: Equatable, Sendable {
        /// Waiting for the one scan.
        case scanning
        /// The scanned text is not a NapCat pairing code. Final.
        case refused
        /// The ceremony's one biometric match is under way.
        case confirming
        /// The one response is being written.
        case saving
        /// The response is saved; the key is provisional until the owner
        /// confirms the codes match, before `until`.
        case waiting(KeyFingerprint, until: Date)
        /// Confirmed: the key is the committed one. Final.
        case paired(KeyFingerprint)
        /// Final; the provisional key is gone.
        case failed(Failure)
        /// The owner closed it. Final; the provisional key is gone.
        case cancelled
        /// The window closed first. Final; the provisional key is gone.
        case expired

        var isFinal: Bool {
            switch self {
            case .scanning, .confirming, .saving, .waiting: return false
            case .refused, .paired, .failed, .cancelled, .expired: return true
            }
        }
    }

    enum Failure: Equatable, Sendable, CaseIterable {
        /// No key could be made (no Secure Enclave, or the keychain refused).
        case noKey
        /// The biometric match did not happen.
        case notConfirmed
        /// The new key did not sign its proof.
        case notSigned
        /// A response for this code was saved already.
        case alreadyAnswered
        /// Nothing was saved.
        case unsent
        /// iCloud did not confirm the save.
        case unconfirmed
        /// The confirm came, but the key could not be kept.
        case notKept
        /// The camera's scanner would not start: nothing was scanned.
        case noCamera
    }

    /// The window from the scan: the Mac's code lives five minutes.
    nonisolated static let window: TimeInterval = 300

    /// What the biometric prompt says the match is for. Fixed words.
    nonisolated static let reason = "Confirm it's you to pair this iPhone with your Mac."

    private(set) var phase = Phase.scanning
    /// When the ceremony's window closes; nil before the scan.
    private(set) var deadline: Date?
    /// Whether the ceremony's match can happen here, as last read.
    private(set) var biometry: BiometricAvailability
    @ObservationIgnored private let keyring: PhoneKeyring
    @ObservationIgnored private let biometrics: any BiometricGate
    @ObservationIgnored private let writer: any PairingResponseWriter
    @ObservationIgnored private let clock: () -> Date

    init(keyring: PhoneKeyring, biometrics: any BiometricGate, writer: any PairingResponseWriter,
         clock: @escaping () -> Date = Date.init) {
        self.keyring = keyring
        self.biometrics = biometrics
        self.writer = writer
        self.clock = clock
        self.biometry = biometrics.availability()
    }

    /// Re-reads whether the match can happen, asking for nothing (the sheet
    /// does, as it appears and as the app returns to the foreground: the
    /// owner may have set up Face ID meanwhile).
    func refreshBiometry() {
        let current = biometrics.availability()
        if current != biometry { biometry = current }
    }

    /// The one scan. Anything after the first is ignored, and so is a scan
    /// while no match can happen: it is not taken, and the ceremony waits
    /// at its start. The code comes from the camera alone (`ScannedCode`,
    /// S-PAIR-C1.6), or from a fixture launch's own code.
    func scanned(_ code: ScannedCode) async {
        guard phase == .scanning else { return }
        refreshBiometry()
        guard case .available = biometry else { return }
        deadline = clock().addingTimeInterval(Self.window)
        guard let scan = ScannedPairing(code) else {
            phase = .refused
            return
        }
        guard let publicKey = keyring.makeProvisional(pinning: scan.mac),
              let fingerprint = KeyFingerprint(phoneKey: publicKey, mac: scan.mac) else {
            end(.failed(.noKey))
            return
        }
        phase = .confirming
        guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason) else {
            if phase == .confirming { end(.failed(.notConfirmed)) }
            return
        }
        guard phase == .confirming, isOpen else {
            match.invalidate()
            if !phase.isFinal { end(.expired) }
            return
        }
        guard let response = Self.response(scan, publicKey: publicKey, keyring: keyring, match: match) else {
            end(.failed(.notSigned))
            return
        }
        phase = .saving
        let outcome = await writer.write(response)
        guard phase == .saving else { return }
        guard isOpen else {
            end(.expired)
            return
        }
        switch outcome {
        case .saved: phase = .waiting(fingerprint, until: deadline ?? clock())
        case .alreadyAnswered: end(.failed(.alreadyAnswered))
        case .failed: end(.failed(.unsent))
        case .unconfirmed: end(.failed(.unconfirmed))
        }
    }

    /// The owner saw the same code on both devices: the key is committed,
    /// replacing any earlier pairing, once its item pins the Mac key the
    /// shown code was computed over. Only while waiting, inside the window.
    func confirmCodesMatch() {
        guard case .waiting(let fingerprint, _) = phase else { return }
        guard isOpen else {
            end(.expired)
            return
        }
        guard keyring.commitProvisional(pinning: fingerprint.mac) else {
            end(.failed(.notKept))
            return
        }
        phase = .paired(fingerprint)
    }

    /// The live scanner would not start (the camera can't be used): the
    /// ceremony ends at its start, so the screen says why and offers Scan
    /// Again instead of a dark viewfinder. Only before the scan.
    func scannerFailed() {
        guard phase == .scanning else { return }
        end(.failed(.noCamera))
    }

    /// The owner closed the ceremony: the provisional key goes, the
    /// committed one stays.
    func cancel() {
        guard !phase.isFinal else { return }
        end(.cancelled)
    }

    /// Ends the ceremony once its window has closed.
    func tick() {
        guard !phase.isFinal, phase != .scanning, !isOpen else { return }
        end(.expired)
    }

    /// A new ceremony, after one that ended without pairing: one scan each.
    func restart() {
        switch phase {
        case .refused, .failed, .cancelled, .expired:
            deadline = nil
            phase = .scanning
        case .scanning, .confirming, .saving, .waiting, .paired:
            return
        }
    }

    private var isOpen: Bool {
        guard let deadline else { return false }
        return clock() < deadline
    }

    private func end(_ final: Phase) {
        keyring.discardProvisional()
        phase = final
    }

    /// The response for the scanned code and the new key: its record name,
    /// the confirmation MAC keyed by the nonce over both keys, and the proof
    /// over the nonce and both keys, signed with the provisional key under
    /// `match`, which is spent whatever happens.
    static func response(_ scan: ScannedPairing, publicKey: [UInt8], keyring: PhoneKeyring, match: any BiometricMatch) -> PairingResponse? {
        guard let proofMessage = scan.proofMessage(phoneKey: publicKey), let confirmation = scan.confirmation(phoneKey: publicKey),
              let recordName = scan.recordName() else {
            match.invalidate()
            return nil
        }
        guard case .signed(let proof) = keyring.signProvisional(proofMessage, match: match) else { return nil }
        return PairingResponse(recordName: recordName, wireVersion: ApprovalWire.wireVersion, publicKey: Data(publicKey),
                               confirmation: confirmation, proof: proof)
    }
}

/// A pairing code read strictly (pairing v2, #356): `PairingV2`'s payload
/// read, wrapped where it is made. It holds the nonce, which never leaves
/// it, and the Mac key the code carries, checked as a point on the curve
/// before anything is made. Built from the camera's scan alone and held in
/// `scanned`'s locals only; it describes, prints and reflects as its type's
/// name alone.
struct ScannedPairing: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The Mac key the code carries.
    let mac: PinnedMacKey
    private let nonce: [UInt8]

    /// nil unless `code` is a pairing v2 code, read strictly, whose Mac key
    /// is a P-256 point.
    init?(_ code: ScannedCode) {
        guard let read = PairingV2.readPayload(code.payload), let mac = PinnedMacKey(x963: read.macKey) else { return nil }
        self.mac = mac
        nonce = read.nonce
    }

    /// The pairing response's record name: SHA-256 of the name label and
    /// the nonce, as 64 lowercase hex digits.
    func recordName() -> String? {
        PairingV2.recordNameInput(nonce: nonce).flatMap { ApprovalSigning.pairingRecordName(digest: Array(SHA256.hash(data: $0))) }
    }

    /// The confirmation: HMAC-SHA256 keyed by the nonce over both keys.
    func confirmation(phoneKey: [UInt8]) -> Data? {
        mac.confirmationMessage(phoneKey: phoneKey).map { Data(HMAC<SHA256>.authenticationCode(for: $0, using: SymmetricKey(data: nonce))) }
    }

    /// The message the new key signs: the nonce and both keys.
    func proofMessage(phoneKey: [UInt8]) -> [UInt8]? {
        mac.proofMessage(nonce: nonce, phoneKey: phoneKey)
    }

    var description: String { "ScannedPairing(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
