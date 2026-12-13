import Foundation
import NapCatWire

/// The code both devices show at the end of a pairing (pairing v2, #356):
/// the first 48 bits of the pairing digest, SHA-256 of the wire's digest
/// input over BOTH keys (`PairingV2.pairingDigestInput`: the phone's new
/// key, then the Mac key the scanned code carries), rendered by the shared
/// renderer (`PairingFingerprint`) as 12 hex digits in three groups of four.
/// The Mac takes the same digest from the phone key it fetched and its own
/// key. No code travels on the wire, and the owner's comparison is
/// mandatory on both devices.
///
/// The code keeps the Mac key it was computed over: the confirm commits a
/// key item only when it pins that very key.
struct KeyFingerprint: Equatable, Sendable {
    /// 12 uppercase hex digits.
    let digits: String
    /// The Mac key the code was computed over.
    let mac: PinnedMacKey
    private let shared: PairingFingerprint

    /// nil unless `phoneKey` is an x9.63 P-256 public key other than `mac`.
    init?(phoneKey: [UInt8], mac: PinnedMacKey) {
        guard let digest = mac.pairingDigest(phoneKey: phoneKey), let shared = PairingFingerprint(digest: digest) else { return nil }
        self.shared = shared
        self.mac = mac
        digits = shared.lowercaseHex.uppercased()
    }

    /// The groups of four.
    var groups: [String] { shared.groups }

    /// As shown: `A1B2 C3D4 E5F6`.
    var grouped: String { shared.grouped }

    /// What VoiceOver reads: every character on its own, a pause between
    /// the groups, so a code is compared character by character, never
    /// read as a word or a number.
    var spoken: String { shared.spoken }
}
