import CloudKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing

/// The project of an alert: read from the record's own field, held only where
/// the field is a project label and the sentence holds the same name between
/// its quotation marks, and never taken out of the sentence.
@Suite struct AlertProjectTests {
    /// A name of 64 bytes, the longest the label rule takes.
    static let longest = "a_project_folder_named_in_one_piece_that_is_sixty_four_long_0123"
    /// One byte, 64, each sign of the label's alphabet, and all of it.
    static let labels = ["a", "7", longest, "a b", "a.b", "a_b", "a-b", "a(b)", "a&b", "a+b", "a,b", "AZaz09 ._-()&+,z"]

    /// A named sentence with `name` between the marks.
    static func body(_ name: String) -> String { "A Claude session finished in \u{201C}\(name)\u{201D} after 42 min — 1 still working on this Mac" }

    static func alert(_ body: String, _ project: NSObject?) -> PhoneAlert? {
        CloudKitAlertSource.alert(from: CloudKitAlertSourceTests.macRecord(body: body as NSString, project: project))
    }

    // MARK: Read

    /// A named record of each kind gives its project, the field's exact
    /// bytes, and its other values as a record without the field does.
    @Test(arguments: labels) func aNamedRecordGivesItsProject(_ name: String) throws {
        for (garden, _) in AlertSentenceTests.named {
            let body: String = garden.replacingOccurrences(of: "garden", with: name)
            let alert = try #require(Self.alert(body, name as NSString), "\(body)")
            #expect(alert.project.map { Array($0.utf8) } == Array(name.utf8), "\(body)")
            #expect(alert.id == "session-1790000000123" && alert.lane == .session && alert.firedAt == CloudKitAlertSourceTests.firedAt)
            #expect(Array(alert.body.utf8) == Array(body.utf8))
        }
    }

    // MARK: None, and the alert is there

    struct Refused: CustomTestStringConvertible, Sendable {
        let name: String
        /// What the sentence holds between its marks, so that the field
        /// alone is what is wrong.
        let between: String
        let field: @Sendable () -> NSObject?
        var testDescription: String { name }

        init(_ name: String, _ text: String) {
            (self.name, between, field) = (name, text, { text as NSString })
        }

        init(_ name: String, between: String, _ field: @escaping @Sendable () -> NSObject?) {
            (self.name, self.between, self.field) = (name, between, field)
        }
    }

    static let refused: [Refused] = [
        Refused("no field", between: "garden") { nil },
        Refused("empty", ""),
        Refused("a number", between: "42") { 42 as NSNumber },
        Refused("a date", between: "\(CloudKitAlertSourceTests.firedAt)") { CloudKitAlertSourceTests.firedAt as NSDate },
        Refused("a list", between: "garden") { ["garden"] as NSArray },
        Refused("bytes", between: "garden") { Data("garden".utf8) as NSData },
        Refused("two spaces", "my  garden"),
        Refused("a space before it", " garden"),
        Refused("a space after it", "garden "),
        Refused("65 bytes", longest + "4"),
        Refused("a character outside ASCII", "jard\u{ED}n"),
        Refused("a character that is not seen", "gar\u{200B}den"),
        Refused("a straight quotation mark", "gar\"den"),
        Refused("the closing mark", "gar\u{201D}den"),
        Refused("a line break", "gar\nden"),
        Refused("a slash", "my/garden"),
        Refused("signs alone", "._-"),
    ]

    /// A field that is missing, of another type or no project label: the
    /// alert has no project, and is otherwise the one without the field.
    @Test(arguments: refused) func anyOtherFieldLeavesTheAlertWithoutAProject(_ row: Refused) throws {
        let body: String = Self.body(row.between)
        let alert = try #require(Self.alert(body, row.field()), "the alert is there")
        #expect(alert.project == nil)
        let plain = try #require(Self.alert(body, nil))
        #expect(alert == plain)
    }

    /// None of them is dropped from the list or from a push's direct fetch.
    @Test func noRecordIsDroppedForItsField() async throws {
        let records: [CKRecord] = Self.refused.enumerated().map { at, row in
            CloudKitAlertSourceTests.macRecord(name: "session-\(at)", body: Self.body(row.between) as NSString, project: row.field())
        }
        let source = CloudKitAlertSource(database: FixtureDatabase(records: records, stored: records))
        #expect(try await source.fetchRecent().count == Self.refused.count)
        for record in records {
            let fetched = try await source.fetchAlert(named: record.recordID.recordName)
            #expect(fetched != nil && fetched?.project == nil, "\(record.recordID.recordName)")
        }
    }

    // MARK: The sentence holds the name

    /// A project label in the field, and a sentence that does not hold that
    /// very name between the Mac's marks: no project.
    @Test(arguments: [
        "A Claude session finished after 42 min — 1 still working",
        "A Claude session finished in garden after 42 min — 1 still working on this Mac",
        body("orchard"), body("Garden"), body("garden-tools"), body("my garden"), body("garden "), body("gard"),
        "A Claude session finished in \"garden\" after 42 min", "A Claude session finished in \u{2018}garden\u{2019} after 42 min",
        "A Claude session finished in \u{201C}garden after 42 min", "A Claude session finished in garden\u{201D} after 42 min",
        "A Claude session finished in \u{201D}garden\u{201C} after 42 min", "A Claude session finished in \u{201C}\u{201D} garden",
    ]) func aNameTheSentenceDoesNotHoldIsNotTaken(_ body: String) throws {
        let alert = try #require(Self.alert(body, "garden" as NSString))
        #expect(alert.project == nil, "\(body)")
        #expect(alert == Self.alert(body, nil))
        // The same field, where the sentence does hold it; and held as it
        // stands, never trimmed to fit.
        #expect(Self.alert(Self.body("garden"), "garden" as NSString)?.project == "garden")
        for field in [" garden", "garden "] { #expect(Self.alert(Self.body("garden"), field as NSString)?.project == nil) }
    }

    /// A sentence that names a project gives none by itself.
    @Test func noNameIsTakenOutOfASentence() throws {
        for (body, _) in AlertSentenceTests.named {
            #expect(try #require(Self.alert(body, nil)).project == nil, "\(body)")
            for field in ["", "my  garden", "gar\nden", "orchard"] {
                #expect(try #require(Self.alert(body, field as NSString)).project == nil, "\(body) '\(field)'")
            }
            #expect(PhoneAlert(body: body, lane: .session, firedAt: .now).project == nil)
        }
    }

    // MARK: A record of three fields

    /// It reads as it did, whatever its sentence.
    @Test func aRecordWithoutTheFieldReadsAsItDid() throws {
        for (body, _) in AlertSentenceTests.bodies {
            let record = CloudKitAlertSourceTests.macRecord(body: body as NSString)
            #expect(record.allKeys().count == 3)
            let alert = try #require(CloudKitAlertSource.alert(from: record))
            #expect(alert == PhoneAlert(body: body, lane: .session, firedAt: CloudKitAlertSourceTests.firedAt, recordName: "session-1790000000123"))
        }
    }

    /// A malformed record stays one, with a good project in it too.
    @Test(arguments: CloudKitAlertSourceTests.malformed) func aProjectMendsNoMalformedRecord(_ row: CloudKitAlertSourceTests.Malformed) {
        let record = row.make()
        record[AlertWire.Field.project.rawValue] = "garden" as NSString
        #expect(CloudKitAlertSource.alert(from: record) == nil)
    }

    // MARK: Nothing is drawn by it

    /// The same alerts with the field and without it: the same days, rows,
    /// glyphs, pictures and spoken words. And in the same order where every
    /// second one has it.
    @Test @MainActor func theScreenIsTheSameWithTheFieldAndWithoutIt() throws {
        let now = AlertDayTests.at("2026-12-23 18:17")
        func alerts(_ project: String?) throws -> [PhoneAlert] {
            try AlertSentenceTests.named.enumerated().map { at, sentence in
                let record = CloudKitAlertSourceTests.macRecord(name: "session-\(at)", body: sentence.body as NSString,
                                                                firedAt: now.addingTimeInterval(Double(at) * -7_200) as NSDate, project: project as NSString?)
                return try #require(CloudKitAlertSource.alert(from: record))
            }
        }
        let (with, without) = (try alerts("garden"), try alerts(nil))
        #expect(with.allSatisfy { $0.project == "garden" } && without.allSatisfy { $0.project == nil }, "vacuity")
        let mixed: [PhoneAlert] = with.indices.map { $0.isMultiple(of: 2) ? without[$0] : with[$0] }
        #expect(mixed.enumerated().allSatisfy { ($1.project == nil) == $0.isMultiple(of: 2) } && mixed.count > 3, "vacuity")
        func merged(_ alerts: [PhoneAlert]) -> [String] { AlertFeed.merge([], with: alerts.reversed(), limit: 50).map(\.id) }
        #expect(merged(with) == merged(without) && merged(mixed) == merged(without))
        func days(_ alerts: [PhoneAlert]) -> [AlertDay] { AlertDay.days(alerts, now: now, calendar: AlertDayTests.berlin) }
        #expect(days(with).map(\.heading) == days(without).map(\.heading) && days(with).count > 1)
        #expect(days(with).map { $0.alerts.map(\.id) } == days(without).map { $0.alerts.map(\.id) })
        #expect(days(mixed).map { $0.alerts.map(\.id) } == days(without).map { $0.alerts.map(\.id) })
        for (one, other) in zip(with, without) {
            let (row, plain) = (AlertRow(alert: one, time: AlertRowTests.time), AlertRow(alert: other, time: AlertRowTests.time))
            #expect(row.spoken == plain.spoken && one.symbol == other.symbol)
            for size in [DynamicTypeSize.large, .accessibility5] {
                let picture = try #require(TextProbe.picture(row, width: 343, size: size))
                #expect(picture.looksLike(try #require(TextProbe.picture(plain, width: 343, size: size))), "\(size) \(one.body)")
                #expect(TextProbe.read(row, width: 343, size: size).count == TextProbe.read(plain, width: 343, size: size).count)
            }
        }
    }

    // MARK: The source

    typealias Source = CloudKitStructureTests.Source
    static let sentenceFile = "Model/AlertSentence.swift"

    /// Every place the app reads an alert record's fields: the subscription's
    /// text, the query's order, and the one reader.
    static let fieldSites = CloudKitStructureTests.appSites([sourceFile: [
        "info.alertLocalizationArgs = [AlertWire.Field.body.rawValue]": 1,
        "query.sortDescriptors = [NSSortDescriptor(key: AlertWire.Field.firedAt.rawValue, ascending: false)]": 1,
        "let body = record[AlertWire.Field.body.rawValue] as? String, !body.isEmpty,": 1,
        "let rawLane = record[AlertWire.Field.lane.rawValue] as? String,": 1,
        "let firedAt = record[AlertWire.Field.firedAt.rawValue] as? Date else { return nil }": 1,
        "return PhoneAlert(body: body, lane: lane, firedAt: firedAt, project: record[AlertWire.Field.project.rawValue] as? String,": 1,
    ]])
    /// The marks: spelled once, and used only to ask a sentence whether it
    /// holds a name.
    static let markSites = CloudKitStructureTests.appSites([sentenceFile: [
        #"private static let nameMarks = (opening: "\u{201C}", closing: "\u{201D}")"#: 1,
        "body.utf8.contains((nameMarks.opening + name + nameMarks.closing).utf8)": 2,
    ]])
    static let sourceFile = "Live/CloudKitAlertSource.swift"
    /// Every line of the reader's file that logs, as written: fixed words, a
    /// count, a code or a closed outcome, and nothing a record holds.
    static let logSites: [String: Int] = [
        #"private static let logger = Logger(subsystem: "com.muratalkan.napcat.phone", category: "cloudkit")"#: 1,
        #"Self.logger.error("account check failed (code \(Self.code(of: error)))")"#: 1,
        #"Self.logger.info("skipped \(records.count - alerts.count) malformed record(s)")"#: 1,
        #"Self.logger.info("skipped 1 malformed pushed record")"#: 1,
        #"Self.logger.info("push subscription created")"#: 1,
        #"Self.logger.error("push subscription not created (code \(Self.code(of: error)))")"#: 1,
        #"Self.logger.error("push subscription check failed (code \(Self.code(of: error)))")"#: 1,
        #"if outcome != .saved { logger.error("decision not saved (\(outcome.rawValue, privacy: .public))") }"#: 1,
        #"if outcome != .saved { logger.error("pairing response not saved (\(outcome.rawValue, privacy: .public))") }"#: 1,
        #"if !missing { logger.error("approvals zone lookup failed (code \(code(of: error)))") }"#: 1,
        #"if case .failure(let error) = result { logger.error("approvals zone not created (code \(code(of: error)))") }"#: 2,
        #"logger.error("prompt subscription check failed (code \(code(of: error)))")"#: 1,
        #"logger.error("prompt subscription not created (code \(code(of: error)))")"#: 1,
        #"logger.error("prompt subscription not removed (code \(code(of: error)))")"#: 1,
        #"logger.error("prompt snapshot failed (code \(code(of: error)))")"#: 1,
        #"logger.error("offer subscription check failed (code \(code(of: error)))")"#: 1,
        #"logger.error("offer subscription not created (code \(code(of: error)))")"#: 1,
        #"logger.error("offer subscription not removed (code \(code(of: error)))")"#: 1,
    ]
    static let checkShape = "self.project = project.flatMap { Self.holds($0, namedIn: body) ? $0 : nil }"

    static func failures(_ app: [Source]) -> [String] {
        let code: [Source] = app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        var failures: [String] = []
        for copy in CloudKitStructureTests.constructorScanCopies(code) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bAlertWire\s*\.\s*Field\b"#, in: copy, allowed: fieldSites,
                                                               rule: "one place reads an alert record's fields")
            failures += CloudKitStructureTests.appSiteFailures(#"\bnameMarks\b"#, in: copy, allowed: markSites,
                                                               rule: "the marks only ask whether a sentence holds a name")
            let spelled = copy.flatMap { source in
                CloudKitStructureTests.matches(#"(?i)201[CD]|[\x{201C}\x{201D}]"#, in: source.text).map { _ in source.path }
            }
            if spelled != Array(repeating: "\(CloudKitStructureTests.appDir)/\(sentenceFile)", count: 2) {
                failures.append("the marks are spelled once: \(spelled)")
            }
            failures += copy.filter { CloudKitStructureTests.hits(#"(?i)\blogger\b[^\n]*project"#, in: $0.text) }.map { "\($0.path) logs a project" }
            let reader: String = copy.first { $0.path == "\(CloudKitStructureTests.appDir)/\(sourceFile)" }?.text ?? ""
            failures += CloudKitStructureTests.siteFailures(#"\blogger\b"#, in: reader, file: sourceFile, allowed: logSites, rule: "no line logs what a record holds")
            for pattern in SigningKeyStructureTests.otherLogging {
                let found: Int = CloudKitStructureTests.matches(pattern, in: reader).count
                if found != (pattern == #"\bLogger\b"# ? 1 : 0) { failures.append("'\(pattern)' in \(sourceFile): its one logger is its one way to log") }
            }
        }
        let alert = SettingsReachabilityTests.flat(app.first { $0.path == "\(CloudKitStructureTests.appDir)/Model/PhoneAlert.swift" }?.text ?? "")
        if !alert.contains(checkShape) { failures.append("an alert checks the project it is given") }
        return CloudKitStructureTests.unique(failures)
    }

    @Test func onePlaceReadsTheFieldAndNoneReadsTheSentenceForAName() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.failures(app).isEmpty, "\(Self.failures(app))")
        func adding(_ file: String, _ text: String) -> [Source] {
            app.map { $0.path == "\(CloudKitStructureTests.appDir)/\(file)" ? ($0.path, $0.text + "\n" + text + "\n") : $0 }
        }
        let canaries: [(String, [Source])] = [
            ("a second reader", adding("Model/AlertFeed.swift", "let spare = AlertWire.Field.project")),
            ("the field in backticks", adding("Model/AlertFeed.swift", "let spare = AlertWire.`Field`.project")),
            ("the marks spelled again", adding("Screen/AlertRow.swift", #"let spare = "\u{201c}""#)),
            ("a mark as itself", adding("Screen/AlertRow.swift", "let spare = \"\u{201D}\"")),
            ("the name read out of the sentence", adding(Self.sentenceFile, "let spare = body.split(separator: nameMarks.opening)")),
            ("a project in a log line", adding("Model/AlertFeed.swift", #"func spare() { logger.info("\(alert.project ?? "")") }"#)),
            ("a record in a log line", app.map { ($0.path, $0.text.replacingOccurrences(of: "malformed pushed record\")", with: "malformed pushed record \\(record)\")")) }),
            ("a record printed", adding(Self.sourceFile, "func spare(_ record: CKRecord) { print(record) }")),
            ("an alert that takes any project", app.map { ($0.path, $0.text.replacingOccurrences(of: Self.checkShape, with: "self.project = project")) }),
        ]
        for (name, mutant) in canaries {
            #expect(mutant.map(\.text) != app.map(\.text), "canary '\(name)' did not apply")
            #expect(!Self.failures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
    }
}
