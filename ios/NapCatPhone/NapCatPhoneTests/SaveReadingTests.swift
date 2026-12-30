import CloudKit
import Foundation
@testable import NapCatPhone
import NapCatWire
import Testing

// MARK: - BEGIN SAVE READING ROWS
// This region is byte-identical in Tests/NapCatTests/SaveReadingTests.swift
// and ios/NapCatPhone/NapCatPhoneTests/SaveReadingTests.swift: the Mac's
// `SaveReadingTwinTests` compares the two, so each device runs these exact
// rows against its own reading. It names nothing of either app.

/// What a save's two answers come to, as these rows name it.
enum SaveReading: String, Sendable {
    /// The record is saved.
    case saved
    /// A record is there already under its name.
    case taken
    /// Nothing was saved.
    case nothingSaved
    /// It may or may not have been saved.
    case open
}

/// The answers CloudKit can give to the save of one new record, and what
/// each device reads. A row is named by its shape: `CK n` is an error of
/// CloudKit's domain with code n, `URL n` one of the URL loading system's,
/// `X n` one of another domain, and `/` stands over the error directly under
/// it. The two devices read alike but in the eight rows that rest on a
/// transport error that says that no connection was made: on the Mac a
/// network answer never reads as not saved.
enum SaveReadingRows {
    // MARK: The lists

    /// The codes by which iCloud, or the account, says no.
    static let refusalCodes: Set<Int> = [5, 7, 8, 9, 10, 12, 25, 26, 28, 36]
    /// The network codes.
    static let networkCodes: Set<Int> = [3, 4]
    /// The transport errors that say that no connection was made: seven on
    /// the iPhone; the Mac has none.
    static let phoneNoConnectionCodes: Set<Int> = [-1003, -1004, -1006, -1009, -1018, -1019, -1020]
    static let macNoConnectionCodes: Set<Int> = []
    /// How many levels under an error are read.
    static let depth = 8

    // MARK: The errors

    static func error(_ domain: String, _ code: Int, over under: NSError? = nil, info: [String: Any] = [:]) -> NSError {
        var info = info
        if let under { info[NSUnderlyingErrorKey] = under }
        return NSError(domain: domain, code: code, userInfo: info)
    }
    static func ck(_ code: Int, _ under: NSError? = nil) -> NSError { error(CKErrorDomain, code, over: under) }
    static func url(_ code: Int, _ under: NSError? = nil) -> NSError { error(NSURLErrorDomain, code, over: under) }
    static func x(_ code: Int = 1, _ under: NSError? = nil) -> NSError { error("fixture", code, over: under) }
    /// `count` levels of `X 1`, then `last`.
    static func levels(_ count: Int, then last: NSError? = nil) -> NSError? {
        (0..<count).reduce(last) { under, _ in x(1, under) }
    }
    /// An error that carries `several` as its list of underlying errors.
    static func listing(_ domain: String, _ code: Int, _ several: Any) -> NSError {
        error(domain, code, info: [NSMultipleUnderlyingErrorsKey: several])
    }
    /// An error whose underlying entry is a string.
    static func string(_ domain: String, _ code: Int) -> NSError {
        error(domain, code, info: [NSUnderlyingErrorKey: "fixture"])
    }
    /// A partial failure of these items, over `under`.
    static func partial(_ items: [NSError], _ under: NSError? = nil) -> NSError {
        var byItem: [AnyHashable: Any] = [:]
        for (index, item) in items.enumerated() { byItem["item-\(index)"] = item }
        return error(CKErrorDomain, 2, over: under, info: [CKPartialErrorsByItemIDKey: byItem])
    }

    // MARK: One error

    /// One error, read in two places: as the record's own result under a
    /// batch that succeeded, and as the batch's with no result of the
    /// record's own. The reading is the same in both.
    struct ErrorRow: CustomTestStringConvertible, Sendable {
        let name: String
        let error: NSError
        let phone: SaveReading
        let mac: SaveReading
        /// Read as the batch's result alone.
        let batchOnly: Bool
        var testDescription: String { name }

        init(_ name: String, _ error: NSError, _ reading: SaveReading, mac: SaveReading? = nil, batchOnly: Bool = false) {
            self.name = name
            self.error = error
            phone = reading
            self.mac = mac ?? reading
            self.batchOnly = batchOnly
        }
    }

    static let errors: [ErrorRow] = Array([refusals, networks, unreadable, others, takens, partials].joined())

    static let refusals: [ErrorRow] = [
        ErrorRow("CK 25", ck(25), .nothingSaved),
        ErrorRow("CK 26", ck(26), .nothingSaved),
        ErrorRow("CK 12", ck(12), .nothingSaved),
        ErrorRow("CK 9", ck(9), .nothingSaved),
        ErrorRow("CK 25 / URL -999", ck(25, url(-999)), .open),
        ErrorRow("CK 25 / URL -1017", ck(25, url(-1017)), .open),
        ErrorRow("CK 25 / URL -1206", ck(25, url(-1206)), .open),
        ErrorRow("CK 9 / URL -1009", ck(9, url(-1009)), .nothingSaved, mac: .open),
        ErrorRow("CK 25 / X 1", ck(25, x()), .nothingSaved),
        ErrorRow("CK 25 / X 1 / URL -1001", ck(25, x(1, url(-1001))), .open),
    ]

    static let networks: [ErrorRow] = [
        ErrorRow("CK 3", ck(3), .open),
        ErrorRow("CK 4", ck(4), .open),
        ErrorRow("CK 3 / URL -1009", ck(3, url(-1009)), .nothingSaved, mac: .open),
        ErrorRow("CK 4 / URL -1004", ck(4, url(-1004)), .nothingSaved, mac: .open),
        ErrorRow("CK 4 / URL -1001", ck(4, url(-1001)), .open),
        ErrorRow("CK 3 / URL -1005", ck(3, url(-1005)), .open),
        ErrorRow("CK 4 / URL -1011", ck(4, url(-1011)), .open),
        ErrorRow("CK 4 / URL -997", ck(4, url(-997)), .open),
        ErrorRow("CK 4 / URL -1200", ck(4, url(-1200)), .open),
        ErrorRow("CK 3 / URL -1202", ck(3, url(-1202)), .open),
        ErrorRow("CK 3 / X 1 / URL -1009", ck(3, x(1, url(-1009))), .nothingSaved, mac: .open),
        ErrorRow("CK 3 / URL -1009 / URL -1001", ck(3, url(-1009, url(-1001))), .open),
        ErrorRow("CK 3 / URL -1009 / X 1", ck(3, url(-1009, x())), .nothingSaved, mac: .open),
    ]

    /// What hangs under an error is read to the eighth level; an error that
    /// cannot be read whole reads open.
    static let unreadable: [ErrorRow] = [
        ErrorRow("CK 25, eight levels of X 1", ck(25, levels(8)), .nothingSaved),
        ErrorRow("CK 25, nine levels of X 1", ck(25, levels(9)), .open),
        ErrorRow("CK 25, seven levels of X 1, then URL -1001", ck(25, levels(7, then: url(-1001))), .open),
        ErrorRow("CK 3, seven levels of X 1, then URL -1009", ck(3, levels(7, then: url(-1009))), .nothingSaved, mac: .open),
        ErrorRow("CK 25 listing X 1", listing(CKErrorDomain, 25, [x()]), .open),
        ErrorRow("CK 25 / X 1 listing X 1", ck(25, listing("fixture", 1, [x()])), .open),
        ErrorRow("CK 3 / URL -1009 listing X 1", ck(3, listing(NSURLErrorDomain, -1009, [x()])), .open),
        ErrorRow("CK 25 listing nothing", listing(CKErrorDomain, 25, [NSError]()), .nothingSaved),
        ErrorRow("CK 25 with a string for its list", listing(CKErrorDomain, 25, "fixture"), .open),
        ErrorRow("CK 25 / a string", string(CKErrorDomain, 25), .open),
        ErrorRow("CK 25 / X 1 / a string", ck(25, string("fixture", 1)), .open),
    ]

    static let others: [ErrorRow] = [
        ErrorRow("CK 6", ck(6), .open),
        ErrorRow("CK 15", ck(15), .open),
        ErrorRow("CK 1", ck(1), .open),
        ErrorRow("CK 34", ck(34), .open),
        ErrorRow("CK 20", ck(20), .open),
        ErrorRow("CK 9999", ck(9999), .open),
        ErrorRow("X 25", x(25), .open),
        ErrorRow("URL -1009", url(-1009), .open),
    ]

    static let takens: [ErrorRow] = [
        ErrorRow("CK 14", ck(14), .taken),
        ErrorRow("CK 14 / X 1", ck(14, x()), .taken),
        ErrorRow("CK 14 / URL -1001", ck(14, url(-1001)), .open),
        ErrorRow("CK 14 / URL -1009", ck(14, url(-1009)), .open),
        ErrorRow("CK 14 listing X 1", listing(CKErrorDomain, 14, [x()]), .open),
        ErrorRow("CK 14, nine levels of X 1", ck(14, levels(9)), .open),
    ]

    /// A partial failure of one item, with nothing under the partial failure
    /// itself, reads as that item's error; the batch's alone.
    static let partials: [ErrorRow] = [
        ErrorRow("a partial failure of CK 25", partial([ck(25)]), .nothingSaved, batchOnly: true),
        ErrorRow("a partial failure of CK 14", partial([ck(14)]), .taken, batchOnly: true),
        ErrorRow("a partial failure of CK 25, over X 1", partial([ck(25)], x()), .open, batchOnly: true),
        ErrorRow("a partial failure of CK 25 and CK 25", partial([ck(25), ck(25)]), .open, batchOnly: true),
        ErrorRow("a partial failure of CK 3 / URL -1009", partial([ck(3, url(-1009))]), .nothingSaved, mac: .open, batchOnly: true),
    ]

    // MARK: The pair

    enum Answer: Sendable {
        case success
        case failure(NSError)
        var result: Result<Void, any Error> {
            switch self {
            case .success: return .success(())
            case .failure(let error): return .failure(error)
            }
        }
    }

    /// The record's own result (nil: none), and the batch's.
    struct PairRow: CustomTestStringConvertible, Sendable {
        let name: String
        let record: Answer?
        let batch: Answer
        let phone: SaveReading
        let mac: SaveReading
        var testDescription: String { name }

        init(_ name: String, _ record: Answer?, _ batch: Answer, _ reading: SaveReading, mac: SaveReading? = nil) {
            self.name = name
            self.record = record
            self.batch = batch
            phone = reading
            self.mac = mac ?? reading
        }
    }

    static let pairs: [PairRow] = [
        PairRow("saved, batch success", .success, .success, .saved),
        PairRow("saved, batch CK 25", .success, .failure(ck(25)), .open),
        PairRow("saved, batch CK 14", .success, .failure(ck(14)), .open),
        PairRow("saved, batch CK 3 / URL -1009", .success, .failure(ck(3, url(-1009))), .open),
        PairRow("saved, batch CK 1", .success, .failure(ck(1)), .open),
        PairRow("none, batch success", nil, .success, .open),
        PairRow("none, batch CK 14", nil, .failure(ck(14)), .taken),
        PairRow("none, batch CK 25", nil, .failure(ck(25)), .nothingSaved),
        PairRow("none, batch CK 4 / URL -1001", nil, .failure(ck(4, url(-1001))), .open),
        PairRow("CK 25, batch success", .failure(ck(25)), .success, .nothingSaved),
        PairRow("CK 25, batch CK 25", .failure(ck(25)), .failure(ck(25)), .nothingSaved),
        PairRow("CK 25, batch CK 9", .failure(ck(25)), .failure(ck(9)), .nothingSaved),
        PairRow("CK 25, batch CK 4 / URL -1001", .failure(ck(25)), .failure(ck(4, url(-1001))), .open),
        PairRow("CK 25, batch CK 1", .failure(ck(25)), .failure(ck(1)), .open),
        PairRow("CK 25, batch CK 14", .failure(ck(25)), .failure(ck(14)), .open),
        PairRow("CK 25, batch X 1", .failure(ck(25)), .failure(x()), .open),
        PairRow("CK 14, batch success", .failure(ck(14)), .success, .taken),
        PairRow("CK 14, batch CK 4 / URL -1001", .failure(ck(14)), .failure(ck(4, url(-1001))), .taken),
        PairRow("CK 14, batch CK 25", .failure(ck(14)), .failure(ck(25)), .taken),
        PairRow("CK 14, batch CK 14", .failure(ck(14)), .failure(ck(14)), .taken),
        PairRow("CK 1, batch success", .failure(ck(1)), .success, .open),
        PairRow("CK 1, batch CK 25", .failure(ck(1)), .failure(ck(25)), .open),
        PairRow("CK 1, batch CK 14", .failure(ck(1)), .failure(ck(14)), .open),
        PairRow("CK 1, batch CK 1", .failure(ck(1)), .failure(ck(1)), .open),
        PairRow("CK 4 / URL -1001, batch success", .failure(ck(4, url(-1001))), .success, .open),
        PairRow("CK 14 / URL -1001, batch success", .failure(ck(14, url(-1001))), .success, .open),
        PairRow("CK 3 / URL -1009, batch CK 3 / URL -1009", .failure(ck(3, url(-1009))), .failure(ck(3, url(-1009))),
                .nothingSaved, mac: .open),
    ]

    /// The rows the two devices read apart: none but these.
    static let readApart: Set<String> = [
        "CK 3 / URL -1009", "CK 4 / URL -1004", "CK 9 / URL -1009", "CK 3 / X 1 / URL -1009", "CK 3 / URL -1009 / X 1",
        "CK 3, seven levels of X 1, then URL -1009", "a partial failure of CK 3 / URL -1009",
        "CK 3 / URL -1009, batch CK 3 / URL -1009",
    ]
}
// MARK: - END SAVE READING ROWS

/// The iPhone's one reading of a save's two answers
/// (`CloudKitAlertSource.decisionOutcome`), run over the shared rows by the
/// iPhone's column.
@Suite struct SaveReadingTests {
    typealias Rows = SaveReadingRows

    static func reading(_ record: Result<Void, any Error>?, _ batch: Result<Void, any Error>) -> SaveReading {
        switch CloudKitAlertSource.decisionOutcome(record: record, batch: batch) {
        case .saved: return .saved
        case .alreadyAnswered: return .taken
        case .failed: return .nothingSaved
        case .unconfirmed: return .open
        }
    }

    /// One error's reading in its two places: the record's own result under
    /// a batch that succeeded, then the batch's with no result of the
    /// record's own.
    static func readings(_ error: NSError) -> [SaveReading] {
        [reading(.failure(error), .success(())), reading(nil, .failure(error))]
    }

    @Test(arguments: Rows.errors)
    func eachErrorReadsAsItsRowSays(_ row: Rows.ErrorRow) {
        let readings: [SaveReading] = Self.readings(row.error)
        if !row.batchOnly { #expect(readings[0] == row.phone, "\(row.name), as the record's own result") }
        #expect(readings[1] == row.phone, "\(row.name), as the batch's result")
    }

    @Test(arguments: Rows.pairs)
    func eachPairOfAnswersReadsAsItsRowSays(_ row: Rows.PairRow) {
        #expect(Self.reading(row.record?.result, row.batch.result) == row.phone, "\(row.name)")
    }

    /// The iPhone's lists hold exactly the rows' numbers, and it reads as
    /// many levels.
    @Test func theListsHoldTheRowsNumbers() {
        #expect(Set(CloudKitAlertSource.nothingSavedCodes.map(\.rawValue)) == Rows.refusalCodes)
        #expect(Set(CloudKitAlertSource.networkCodes.map(\.rawValue)) == Rows.networkCodes)
        #expect(CloudKitAlertSource.noConnectionCodes == Rows.phoneNoConnectionCodes)
        #expect(Rows.refusalCodes.count == 10 && Rows.networkCodes.count == 2 && Rows.phoneNoConnectionCodes.count == 7)
        #expect(CloudKitAlertSource.chainDepth == Rows.depth)
    }

    /// Every CloudKit code with nothing under it, in both places: nothing was
    /// saved for exactly the refusals, taken for one, and open for every
    /// other, the network codes among them.
    @Test func onlyTheRefusalsReadAsNotSaved() {
        for code in Array(0...64) + [9_999] {
            let expected: SaveReading = Rows.refusalCodes.contains(code) ? .nothingSaved : code == 14 ? .taken : .open
            #expect(Self.readings(Rows.ck(code)) == [expected, expected], "CK \(code)")
        }
    }

    /// Every error of the URL loading system, in both places: under a network
    /// code and under a refusal nothing was saved for exactly those that say
    /// that no connection was made; every other reads open, and so does each
    /// one under a name taken and under a code that is none of these.
    @Test(arguments: [3, 4, 25, 14, 1, 6])
    func onlyNoConnectionReadsAsNotSaved(_ code: Int) {
        let numbers = -3_100...10
        let expected: Set<Int> = [14, 1, 6].contains(code) ? [] : Rows.phoneNoConnectionCodes
        for place in 0...1 {
            let readings: [(number: Int, reading: SaveReading)] = numbers.map { ($0, Self.readings(Rows.ck(code, Rows.url($0)))[place]) }
            let notSaved = Set(readings.filter { $0.reading == .nothingSaved }.map(\.number))
            let settled = Set(readings.filter { $0.reading != .open }.map(\.number))
            #expect(notSaved == expected && settled == expected, "CK \(code), place \(place)")
        }
    }

    /// Under a network code only an error of the URL loading system's domain
    /// says that no connection was made: over errors of another domain alone,
    /// one level of them, two or eight, both codes read open in both places.
    @Test(arguments: [3, 4])
    func aNetworkCodeOverAnotherDomainAloneReadsOpen(_ code: Int) {
        let errors: [(name: String, error: NSError)] = [
            ("one level", Rows.ck(code, Rows.x())),
            ("two levels", Rows.ck(code, Rows.x(1, Rows.x()))),
            ("eight levels", Rows.ck(code, Rows.levels(8))),
        ]
        for (name, error) in errors {
            #expect(Self.readings(error) == [.open, .open], "CK \(code), \(name) of X 1")
        }
    }

    /// A row read as the batch's alone reads open as the record's own result:
    /// a partial failure is read as its one item in the batch's place only.
    @Test func aPartialFailureAsTheRecordsOwnResultReadsOpen() {
        let rows: [Rows.ErrorRow] = Rows.errors.filter(\.batchOnly)
        #expect(rows.count == 5)
        for row in rows {
            #expect(Self.reading(.failure(row.error), .success(())) == .open, "\(row.name), as the record's own result")
        }
    }

    /// A partial failure that cannot be read whole reads open as the batch's
    /// result, not as its one item.
    @Test func aPartialFailureThatCannotBeReadWholeReadsOpen() {
        let error: NSError = Rows.partial([Rows.ck(25)], Rows.levels(9))
        #expect(Self.reading(nil, .failure(error)) == .open)
    }

    /// A timeout under a refusal reads open at every level read.
    @Test func aTimeoutIsReadAtEveryLevel() {
        for level in 1...Rows.depth {
            let error = Rows.ck(25, Rows.levels(level - 1, then: Rows.url(-1001)))
            #expect(Self.readings(error) == [.open, .open], "level \(level)")
        }
    }

    /// Each of the iPhone's four saves, read from the operation its writer
    /// hands to the seam: user-initiated and not long-lived, one new record.
    @Test func eachSaveIsUserInitiatedAndNotLongLived() async throws {
        let database = ScriptedApprovalDatabase(ModifyOperationScript([.saved(0), .batchSucceeded]))
        #expect(await CloudKitDecisionWriter(database: database).write(CloudKitDecisionWriterTests.decision) == .saved)
        #expect(await CloudKitPairingResponseWriter(database: database).write(CloudKitPairingWriterTests.response) == .saved)
        #expect(await CloudKitReplyWriter(database: database).write(CloudKitReplyRecordTests.reply) == .saved)
        #expect(await CloudKitStopWriter(database: database).stop() == .stopped)
        let operations = database.submitted
        let types: [String] = [ApprovalWire.RecordType.decision.rawValue, ApprovalWire.RecordType.pairingResponse.rawValue,
                               ReplyWire.RecordType.reply.rawValue, ReplyWire.RecordType.remoteStop.rawValue]
        #expect(operations.compactMap { $0.recordsToSave?.first?.recordType } == types)
        for operation in operations {
            let configuration = try #require(operation.configuration)
            let name = operation.recordsToSave?.first?.recordType ?? "no record"
            #expect(configuration.qualityOfService == .userInitiated, "\(name)")
            #expect(!configuration.isLongLived, "\(name)")
            #expect(operation.recordsToSave?.count == 1 && operation.savePolicy == .ifServerRecordUnchanged && operation.isAtomic, "\(name)")
        }
    }
}

/// One reading on the iPhone: the names that lead to an underlying or a
/// transport error, and the code that says that a name is taken, stand in
/// `CloudKitAlertSource.swift` on the reading's own lines and its lists'
/// alone, and in the reply records' file nowhere. Comments are skipped.
@Suite struct SaveReadingSiteTests {
    typealias Structure = CloudKitStructureTests
    static let underlyingLine = "guard let entry = node.userInfo[NSUnderlyingErrorKey] else { return chain }"
    static let severalLine = "if let several = node.userInfo[NSMultipleUnderlyingErrorsKey], (several as? [Any])?.isEmpty != true { return nil }"
    static let transportLine = #"let transport = under.filter { $0.domain == NSURLErrorDomain }.map(\.code)"#
    static let takenLine = "if code == .serverRecordChanged { return transport.isEmpty ? .alreadyAnswered : .unconfirmed }"
    static let sites: [(name: String, lines: [String: Int])] = [
        ("NSUnderlyingErrorKey", [underlyingLine: 1]),
        ("NSMultipleUnderlyingErrorsKey", [severalLine: 1]),
        ("underlyingErrors", [:]),
        ("NSURLErrorDomain", [transportLine: 1]),
        ("URLError", [
            "URLError.cannotFindHost.rawValue, URLError.cannotConnectToHost.rawValue, URLError.dnsLookupFailed.rawValue,": 3,
            "URLError.notConnectedToInternet.rawValue, URLError.internationalRoamingOff.rawValue,": 2,
            "URLError.callIsActive.rawValue, URLError.dataNotAllowed.rawValue,": 2,
        ]),
        ("serverRecordChanged", [takenLine: 1]),
    ]

    /// `app`: the app's sources as they stand; each is read with its `//`
    /// comments removed, in every scan copy.
    static func readingFailures(_ app: [Structure.Source]) -> [String] {
        var failures: [String] = []
        for file in [Structure.cloudKitFile, Structure.replyRecordsFile] {
            guard let text = app.first(where: { $0.path == file })?.text else {
                failures.append("\(file) is not where this lock looks")
                continue
            }
            for copy in Structure.constructorScanCopies(Structure.codeOnly(text)) {
                for (name, lines) in sites {
                    failures += Structure.siteFailures(#"\b"# + name + #"\b"#, in: copy, file: file,
                                                       allowed: file == Structure.cloudKitFile ? lines : [:],
                                                       rule: "the one reading alone reads a save's error")
                }
            }
        }
        return failures
    }

    @Test func aSavesErrorIsReadAtOneSite() throws {
        let app = try Structure.swiftFiles(under: Structure.appDir)
        #expect(Self.readingFailures(app).isEmpty, "\(Self.readingFailures(app))")
        func mutated(_ file: String, _ change: (String) -> String) -> [Structure.Source] {
            app.map { $0.path == file ? ($0.path, change($0.text)) : $0 }
        }
        for file in [Structure.cloudKitFile, Structure.replyRecordsFile] {
            for (name, _) in Self.sites {
                #expect(!Self.readingFailures(mutated(file) { $0 + "\nlet spare = \(name)\n" }).isEmpty, "\(name) in \(file) passed")
                #expect(!Self.readingFailures(mutated(file) { $0 + "\nlet spare = `\(name)`\n" }).isEmpty,
                        "\(name) in backticks in \(file) passed")
                #expect(Self.readingFailures(mutated(file) { $0 + "\n/// \(name), in a comment.\n" }).isEmpty, "over-match: \(name) in a comment")
            }
            #expect(!Self.readingFailures(app.filter { $0.path != file }).isEmpty, "\(file) gone passed")
        }
        for line in [Self.underlyingLine, Self.severalLine, Self.transportLine, Self.takenLine] {
            #expect(!Self.readingFailures(mutated(Structure.cloudKitFile) { $0 + "\n    \(line)\n" }).isEmpty, "a line a second time passed: \(line)")
        }
    }
}
