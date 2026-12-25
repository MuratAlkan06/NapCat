import NapCatWire
import Testing

/// The receiver links the repository's wire contract — the one source of
/// truth both apps import — and nothing else from the Mac package.
@Suite struct WireLinkTests {
    @Test func theLanesAreTheWireContractsTwo() {
        #expect(AlertWire.Lane.allCases.map(\.rawValue) == ["lid", "session"])
    }

    /// AMENDED (#420, deliberate): `project` joined, which the Mac writes only
    /// on an alert that names one (was: the first three).
    @Test func aRecordCarriesBodyLaneFiredAtAndTheProjectItNames() {
        #expect(AlertWire.Field.allCases.map(\.rawValue) == ["body", "lane", "firedAt", "project"])
    }
}
