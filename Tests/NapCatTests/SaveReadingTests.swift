// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import Testing
@testable import NapCat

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

/// The Mac's one reading of a record save's two answers
/// (`CloudKitMessageSender.saveReading`), run over the shared rows by the
/// Mac's column.
struct SaveReadingTests {
    typealias Rows = SaveReadingRows

    static func reading(_ record: Result<Void, any Error>?, _ batch: Result<Void, any Error>) -> SaveReading {
        switch CloudKitMessageSender.saveReading(record: record, batch: batch) {
        case .saved: return .saved
        case .taken: return .taken
        case .nothingSaved: return .nothingSaved
        case .open: return .open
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
        if !row.batchOnly { #expect(readings[0] == row.mac, "\(row.name), as the record's own result") }
        #expect(readings[1] == row.mac, "\(row.name), as the batch's result")
    }

    @Test(arguments: Rows.pairs)
    func eachPairOfAnswersReadsAsItsRowSays(_ row: Rows.PairRow) {
        #expect(Self.reading(row.record?.result, row.batch.result) == row.mac, "\(row.name)")
    }

    /// Eighty rows, each under a name of its own; the two devices read apart
    /// in exactly the eight that are named, and there the Mac's reading is
    /// open.
    @Test func theDevicesReadApartInTheNamedRowsAlone() {
        var readings: [(name: String, phone: SaveReading, mac: SaveReading)] = Rows.errors.map { ($0.name, $0.phone, $0.mac) }
        readings += Rows.pairs.map { ($0.name, $0.phone, $0.mac) }
        #expect(Rows.errors.count == 53 && Rows.pairs.count == 27)
        #expect(Set(readings.map(\.name)).count == 80, "each row has a name of its own")
        let apart = readings.filter { $0.phone != $0.mac }
        #expect(apart.count == 8 && Set(apart.map(\.name)) == Rows.readApart)
        #expect(apart.allSatisfy { $0.phone == .nothingSaved && $0.mac == .open })
    }

    /// The Mac's lists hold exactly the rows' numbers, and it reads as many
    /// levels.
    @Test func theListsHoldTheRowsNumbers() {
        #expect(Set(CloudKitMessageSender.refusalCodes.map(\.rawValue)) == Rows.refusalCodes)
        #expect(Set(CloudKitMessageSender.networkCodes.map(\.rawValue)) == Rows.networkCodes)
        #expect(Rows.refusalCodes.count == 10 && Rows.networkCodes.count == 2 && Rows.macNoConnectionCodes.isEmpty)
        #expect(CloudKitMessageSender.chainDepth == Rows.depth)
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

    /// Every error of the URL loading system, under a network code, a refusal
    /// and a name taken, in both places: all of them read open.
    @Test(arguments: [3, 4, 25, 14])
    func everyTransportErrorReadsOpen(_ code: Int) {
        let numbers = -3_100...10
        for place in 0...1 {
            let settled: [Int] = numbers.filter { Self.readings(Rows.ck(code, Rows.url($0)))[place] != .open }
            #expect(settled == Array(Rows.macNoConnectionCodes), "CK \(code), place \(place)")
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

    /// The error that says that nothing was saved is handed on: the record's
    /// own where there is one, else the batch's, and a partial failure's one
    /// item for the partial failure.
    @Test func theErrorThatSaysSoIsHandedOn() {
        let rows: [(String, Result<Void, any Error>?, Result<Void, any Error>, Int)] = [
            ("the record's own", .failure(Rows.ck(25)), .success(()), 25),
            ("the record's own before the batch's", .failure(Rows.ck(25)), .failure(Rows.ck(9)), 25),
            ("the batch's", nil, .failure(Rows.ck(9)), 9),
            ("a partial failure's one item", nil, .failure(Rows.partial([Rows.ck(26)])), 26),
        ]
        for (name, record, batch, code) in rows {
            guard case .nothingSaved(let error) = CloudKitMessageSender.saveReading(record: record, batch: batch) else {
                Issue.record("\(name): something may have been saved")
                continue
            }
            #expect(error.domain == CKErrorDomain && error.code == code, "\(name)")
        }
    }
}

/// The rows stand byte for byte the same on both devices.
struct SaveReadingTwinTests {
    static let macFile = "Tests/NapCatTests/SaveReadingTests.swift"
    static let phoneFile = "ios/NapCatPhone/NapCatPhoneTests/SaveReadingTests.swift"
    static let opening = "\n// MARK: - BEGIN SAVE READING ROWS\n"
    static let closing = "\n// MARK: - END SAVE READING ROWS\n"

    /// The one region from the opening marker line through the closing one,
    /// or nil when either marker is missing or doubled.
    static func region(_ text: String) -> String? {
        guard ApprovalChannelStructureTests.count(opening, in: text) == 1, ApprovalChannelStructureTests.count(closing, in: text) == 1,
              let start = text.range(of: opening), let end = text.range(of: closing, range: start.upperBound..<text.endIndex)
        else { return nil }
        return String(text[start.lowerBound..<end.upperBound])
    }

    static func twinFailures(mac: String, phone: String) -> [String] {
        guard let macRows = region(mac), let phoneRows = region(phone) else { return ["a device has no one region of rows"] }
        var failures: [String] = []
        if ApprovalChannelStructureTests.count("ErrorRow(\"", in: macRows) != 53 || ApprovalChannelStructureTests.count("PairRow(\"", in: macRows) != 27 {
            failures.append("the region does not hold the eighty rows")
        }
        if macRows != phoneRows { failures.append("the iPhone's rows drifted from the Mac's — keep the twins alike") }
        return failures
    }

    @Test func thePhoneRunsTheSameRows() throws {
        let mac = try ApprovalSigningVectorTwinTests.file(Self.macFile)
        let phone = try ApprovalSigningVectorTwinTests.file(Self.phoneFile)
        #expect(Self.twinFailures(mac: mac, phone: phone).isEmpty, "\(Self.twinFailures(mac: mac, phone: phone))")
        // The comparison bites: one changed digit, one changed reading, a
        // dropped row, a region missing, a second one.
        let changes: [(name: String, of: String, with: String)] = [
            ("a digit", "ck(25, url(-1017))", "ck(25, url(-1018))"),
            ("a reading", "ErrorRow(\"CK 3\", ck(3), .open),", "ErrorRow(\"CK 3\", ck(3), .nothingSaved),"),
            ("a row", "        ErrorRow(\"CK 34\", ck(34), .open),\n", ""),
            ("the opening", Self.opening, "\n"),
            ("the closing", Self.closing, Self.closing + Self.opening + Self.closing),
        ]
        for change in changes {
            let changed = phone.replacingOccurrences(of: change.of, with: change.with)
            #expect(changed != phone, "vacuity: \(change.name) is there to change")
            #expect(!Self.twinFailures(mac: mac, phone: changed).isEmpty, "\(change.name) changed on the iPhone alone passed")
        }
    }
}

/// One reading per device: the Mac's two record files map a save from
/// `CloudKitMessageSender.saveReading` and read none of its errors
/// themselves. They name nothing that leads to an underlying or a transport
/// error, and none of the alert and ntfy lanes' lists; and, in code, not the
/// code that says that a name is taken.
struct SaveReadingSiteTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    static let files: [String] = [ApprovalRecordPathStructureTests.recordPathFile, ApprovalRecordPathStructureTests.replyRecordsFile]
    /// Named nowhere in either file, a comment included.
    static let names: [String] = [
        "NSUnderlyingErrorKey", "NSMultipleUnderlyingErrorsKey", "underlyingErrors", "NSURLErrorDomain", "URLError",
        "definitiveFailureText", "unconfirmedTransportErrorCodes", "preConnectTransportErrorCodes",
    ]
    /// Named in no code of either file.
    static let takenCode = "serverRecordChanged"

    /// `sources`: Sources/NapCat as it stands, comments in.
    static func readingFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for file in files {
            let text = ApprovalRecordPathStructureTests.text(file, in: sources)
            if !text.contains("CloudKitMessageSender.saveReading(record: record, batch: batch)") {
                failures.append("\(file) does not map its saves from the one reading")
            }
            for name in names where text.contains(name) {
                failures.append("'\(name)' in \(file) — the one reading alone reads a save's error")
            }
            if LidGuardStructureTests.codeOnly(text).contains(takenCode) {
                failures.append("'\(takenCode)' in \(file)'s code — the one reading alone reads a save's error")
            }
        }
        return failures
    }

    @Test func theRecordFilesReadNoSavesErrorThemselves() throws {
        let sources: Sources = try LidGuardStructureTests.swiftSources { $0 }
        #expect(Self.readingFailures(sources).isEmpty, "\(Self.readingFailures(sources))")
        func mutated(_ file: String, _ change: (String) -> String) -> Sources {
            sources.map { $0.name == file ? ($0.name, change($0.text)) : $0 }
        }
        for file in Self.files {
            for name in Self.names + [Self.takenCode] {
                #expect(!Self.readingFailures(mutated(file) { $0 + "\nlet spare = \(name)\n" }).isEmpty, "\(name) in \(file) passed")
            }
            #expect(!Self.readingFailures(mutated(file) { $0 + "\n/// \(Self.names[0])\n" }).isEmpty, "a name in a comment passed")
            #expect(!Self.readingFailures(mutated(file) {
                $0.replacingOccurrences(of: "CloudKitMessageSender.saveReading(", with: "Self.ownReading(")
            }).isEmpty, "a reading of its own in \(file) passed")
            #expect(!Self.readingFailures(sources.filter { $0.name != file }).isEmpty, "\(file) gone passed")
            #expect(Self.readingFailures(mutated(file) { $0 + "\n/// \(Self.takenCode): the name is taken.\n" }).isEmpty,
                    "over-match: the taken code in a comment")
        }
    }
}
