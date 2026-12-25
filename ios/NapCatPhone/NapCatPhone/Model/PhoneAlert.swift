import Foundation
import NapCatWire

/// One received alert: the wire record's fields (`AlertWire.Field`: body,
/// lane, firedAt and, where the alert names a project, project) plus its
/// record name, and nothing else.
struct PhoneAlert: Identifiable, Hashable, Sendable {
    /// The record name. A received alert keeps EXACTLY the name the Mac wrote
    /// (`<lane>-<epoch milliseconds>`, deterministic), so two copies of one
    /// record are one row. A fixture derives a name of the same shape.
    let id: String
    /// The Mac's app-generated message: its closed vocabulary of counts and
    /// minutes and, while project names are switched on at the Mac, one
    /// project's name between quotation marks. No other text from a Claude
    /// session.
    let body: String
    let lane: AlertWire.Lane
    /// When the event happened on the Mac.
    let firedAt: Date
    /// The project the alert is about; nil where it has none. It is the
    /// record's own `project` field, never a part of the sentence, and it is
    /// held only where that field is a project label as it stands
    /// (`ApprovalProjectLabel`) and the sentence holds the same name between
    /// its quotation marks. So whoever reads it needs no second check.
    let project: String?

    /// `project` is the record's field as it came. One that does not hold
    /// leaves the alert without a project, and changes nothing else in it.
    init(body: String, lane: AlertWire.Lane, firedAt: Date, project: String? = nil, recordName: String? = nil) {
        self.id = recordName ?? Self.recordName(lane: lane, firedAt: firedAt)
        self.body = body
        self.lane = lane
        self.firedAt = firedAt
        self.project = project.flatMap { Self.holds($0, namedIn: body) ? $0 : nil }
    }

    private static func holds(_ project: String, namedIn body: String) -> Bool {
        !project.isEmpty && ApprovalProjectLabel.admitsOnTheWire(project) && AlertSentence.names(project, in: body)
    }

    /// The fixtures' record name, `<lane>-<epoch milliseconds>`. Received
    /// alerts never use it: they carry the record's own name.
    static func recordName(lane: AlertWire.Lane, firedAt: Date) -> String {
        "\(lane.rawValue)-\(Int64((firedAt.timeIntervalSince1970 * 1000).rounded()))"
    }
}

/// How a lane presents on a row. The wire has no severity field, so the lane
/// decides: a lid alert means the Mac went to sleep with work in flight
/// (warning); session alerts are routine (nominal). The glyphs are the Mac
/// panel's own (`PanelSymbol.lidAlert`, `PanelSymbol.sessionAlerts`).
extension AlertWire.Lane {
    var title: String {
        switch self {
        case .lid: return "Lid alert"
        case .session: return "Session alert"
        }
    }

    var symbol: String {
        switch self {
        case .lid: return "bell"
        case .session: return "flag.checkered"
        }
    }

    var severity: PhoneSeverity {
        switch self {
        case .lid: return .warning
        case .session: return .nominal
        }
    }
}
