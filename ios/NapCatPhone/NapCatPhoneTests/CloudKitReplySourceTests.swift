import CloudKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// CloudKit's part on the offer subscription's operations (#368), in its
/// documented order: each item's own result, then the batch's.
enum OfferScript {
    static let id: CKSubscription.ID = ReplyWire.offerSubscriptionID

    static let found: @Sendable (CKFetchSubscriptionsOperation) -> Void = { lookup in
        lookup.perSubscriptionResultBlock?(id, .success(CloudKitAlertSource.makeOfferSubscription()))
        lookup.fetchSubscriptionsResultBlock?(.success(()))
    }

    /// Found under the ID, but in another shape.
    static func foundAs(_ change: @escaping @Sendable (CKQuerySubscription) -> Void) -> @Sendable (CKFetchSubscriptionsOperation) -> Void {
        { lookup in
            let subscription: CKQuerySubscription = CloudKitAlertSource.makeOfferSubscription()
            change(subscription)
            lookup.perSubscriptionResultBlock?(id, .success(subscription))
            lookup.fetchSubscriptionsResultBlock?(.success(()))
        }
    }
}

/// F4.1 replies, read and written live (#368): the offer push
/// subscription, the reply snapshot, the offer push, and the live approvals
/// database's admit list for the reply path, on real operations whose
/// callbacks are fired by hand. Nothing reaches iCloud.
@Suite struct CloudKitReplySourceTests {
    typealias Offer = ReplyWire.OfferField

    // MARK: The subscription

    /// Fixed words under the app's title, the default sound, and nothing of
    /// an offer: no desired keys, no localization arguments, no action, no
    /// silent wake. On ReplyOffer records in the approvals zone, on creation
    /// only, under the wire's one ID.
    @Test func theOfferSubscriptionIsFixedWordsWithNoRecordField() throws {
        let subscription = CloudKitAlertSource.makeOfferSubscription()
        #expect(subscription.subscriptionID == ReplyWire.offerSubscriptionID)
        #expect(subscription.recordType == ReplyWire.RecordType.offer.rawValue)
        #expect(subscription.zoneID == CloudKitAlertSource.approvalsZoneID)
        #expect(subscription.querySubscriptionOptions == [.firesOnRecordCreation])
        #expect(subscription.predicate.predicateFormat == "TRUEPREDICATE")
        let info = try #require(subscription.notificationInfo)
        #expect(info.title == "NapCat")
        #expect(info.alertBody == "A session is waiting for your reply.")
        #expect(CloudKitAlertSource.offerNotificationBody == "A session is waiting for your reply.")
        #expect(info.soundName == "default")
        #expect(info.desiredKeys == nil && info.alertLocalizationKey == nil && info.alertLocalizationArgs == nil)
        #expect(info.titleLocalizationArgs == nil && info.subtitleLocalizationArgs == nil && info.subtitle == nil)
        #expect(info.category == nil && info.collapseIDKey == nil)
        #expect(!info.shouldSendContentAvailable && !info.shouldSendMutableContent && !info.shouldBadge)
        #expect(CloudKitAlertSource.isOfferSubscription(subscription))
    }

    /// Any change to the offer subscription's shape: an offer's field in the
    /// push (the label or the context as its words, its title, its payload),
    /// other words, an action, a silent wake, another zone.
    static let changedSubscriptions: [CloudKitPromptSourceTests.Changed] = [
        .init(name: "the label in the payload") { $0.notificationInfo?.desiredKeys = [Offer.label.rawValue] },
        .init(name: "the label as the alert") { $0.notificationInfo?.alertLocalizationArgs = [Offer.label.rawValue] },
        .init(name: "the context as the alert") { $0.notificationInfo?.alertLocalizationArgs = [Offer.context.rawValue] },
        .init(name: "the label as the title") { $0.notificationInfo?.titleLocalizationArgs = [Offer.label.rawValue] },
        .init(name: "the context as the subtitle") { $0.notificationInfo?.subtitleLocalizationArgs = [Offer.context.rawValue] },
        .init(name: "the alert from a key") { $0.notificationInfo?.alertLocalizationKey = "%1$@" },
        .init(name: "other words") { $0.notificationInfo?.alertBody = "notes: All 12 tests pass." },
        .init(name: "another title") { $0.notificationInfo?.title = "Claude" },
        .init(name: "no sound") { $0.notificationInfo?.soundName = nil },
        .init(name: "an action") { $0.notificationInfo?.category = "reply" },
        .init(name: "a collapse key from a field") { $0.notificationInfo?.collapseIDKey = Offer.label.rawValue },
        .init(name: "a silent wake") { $0.notificationInfo?.shouldSendContentAvailable = true },
        .init(name: "a mutable push") { $0.notificationInfo?.shouldSendMutableContent = true },
        .init(name: "no push at all") { $0.notificationInfo = nil },
        .init(name: "the default zone") { $0.zoneID = .default },
        .init(name: "every zone") { $0.zoneID = nil },
    ]

    @Test(arguments: changedSubscriptions)
    func anyOtherSubscriptionIsNotTheOffers(_ row: CloudKitPromptSourceTests.Changed) {
        let subscription = CloudKitAlertSource.makeOfferSubscription()
        row.change(subscription)
        #expect(!CloudKitAlertSource.isOfferSubscription(subscription))
        #expect(!CloudKitAlertSource.isOfferSubscriptionChange(CKModifySubscriptionsOperation(subscriptionsToSave: [subscription],
                                                                                              subscriptionIDsToDelete: nil)))
    }

    /// The three subscriptions are each the others' none: the offer's is no
    /// prompt's or alert's, and neither of those is the offer's.
    @Test func eachSubscriptionIsItsOwn() {
        let offer = CloudKitAlertSource.makeOfferSubscription()
        #expect(!CloudKitAlertSource.isPromptSubscription(offer))
        #expect(!CloudKitAlertSource.isOfferSubscription(CloudKitAlertSource.makePromptSubscription()))
        #expect(!CloudKitAlertSource.isOfferSubscription(CloudKitAlertSource.makeSubscription()))
        let updates = CKQuerySubscription(recordType: ReplyWire.RecordType.offer.rawValue, predicate: NSPredicate(value: true),
                                          subscriptionID: ReplyWire.offerSubscriptionID, options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        updates.zoneID = CloudKitAlertSource.approvalsZoneID
        updates.notificationInfo = offer.notificationInfo
        let statuses = CKQuerySubscription(recordType: ReplyWire.RecordType.status.rawValue, predicate: NSPredicate(value: true),
                                           subscriptionID: ReplyWire.offerSubscriptionID, options: [.firesOnRecordCreation])
        statuses.zoneID = CloudKitAlertSource.approvalsZoneID
        statuses.notificationInfo = offer.notificationInfo
        for subscription in [updates, statuses] {
            #expect(!CloudKitAlertSource.isOfferSubscription(subscription))
        }
    }

    /// The offer push is the prompt push in every part but its words: the
    /// same title, sound, trigger, predicate and zone, no record field, no
    /// action, no silent wake and no changed content; only the record
    /// type, the ID and the fixed words differ.
    @Test func theOfferPushIsThePromptPushsShape() throws {
        let offer = CloudKitAlertSource.makeOfferSubscription()
        let prompt = CloudKitAlertSource.makePromptSubscription()
        #expect(offer.zoneID == prompt.zoneID && offer.querySubscriptionOptions == prompt.querySubscriptionOptions)
        #expect(offer.predicate.predicateFormat == prompt.predicate.predicateFormat && offer.subscriptionType == prompt.subscriptionType)
        let o = try #require(offer.notificationInfo), p = try #require(prompt.notificationInfo)
        #expect(o.title == p.title && o.subtitle == p.subtitle && o.soundName == p.soundName)
        #expect(o.alertLocalizationKey == p.alertLocalizationKey && o.alertLocalizationArgs == p.alertLocalizationArgs)
        #expect(o.titleLocalizationKey == p.titleLocalizationKey && o.titleLocalizationArgs == p.titleLocalizationArgs)
        #expect(o.subtitleLocalizationKey == p.subtitleLocalizationKey && o.subtitleLocalizationArgs == p.subtitleLocalizationArgs)
        #expect(o.alertActionLocalizationKey == p.alertActionLocalizationKey && o.alertLaunchImage == p.alertLaunchImage)
        #expect(o.desiredKeys == p.desiredKeys && o.category == p.category && o.collapseIDKey == p.collapseIDKey)
        #expect(o.shouldBadge == p.shouldBadge && o.shouldSendContentAvailable == p.shouldSendContentAvailable)
        #expect(o.shouldSendMutableContent == p.shouldSendMutableContent)
        #expect(offer.recordType != prompt.recordType && offer.subscriptionID != prompt.subscriptionID && o.alertBody != p.alertBody)
    }

    /// The offer subscription and its whole-shape check are the prompt
    /// subscription's and its check, word for word, but for the record
    /// type, the ID and the words: read from the source, comments removed.
    static let promptToOffer: [(String, String)] = [
        ("ApprovalWire.RecordType.prompt.rawValue", "ReplyWire.RecordType.offer.rawValue"),
        ("ApprovalWire.promptSubscriptionID", "ReplyWire.offerSubscriptionID"), ("promptNotificationBody", "offerNotificationBody"),
    ]
    static let copiedHeads: [(prompt: String, offer: String)] = [
        ("static func makePromptSubscription() -> CKQuerySubscription {", "static func makeOfferSubscription() -> CKQuerySubscription {"),
        ("static func isPromptSubscription(_ subscription: CKSubscription) -> Bool {",
         "static func isOfferSubscription(_ subscription: CKSubscription) -> Bool {"),
    ]

    static func copyFailures(_ source: String) -> [String] {
        let code = CloudKitStructureTests.codeOnly(source)
        var failures: [String] = []
        for (promptHead, offerHead) in copiedHeads {
            guard let prompt = CloudKitStructureTests.body(after: promptHead, in: code),
                  let offer = CloudKitStructureTests.body(after: offerHead, in: code) else {
                failures.append("\(offerHead) or the prompt's moved (the lock would be vacuous)")
                continue
            }
            let original = SettingsReachabilityTests.flat(prompt)
            let copied = promptToOffer.reduce(original) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            if copied == original { failures.append("\(promptHead) names nothing to substitute (the lock would be vacuous)") }
            if SettingsReachabilityTests.flat(offer) != copied { failures.append("\(offerHead) is not the prompt's, word for word") }
        }
        return failures
    }

    @Test func theOfferSubscriptionAndItsCheckCopyThePrompts() throws {
        let file = CloudKitStructureTests.cloudKitFile
        let source = try #require(try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir).first { $0.path == file }).text
        #expect(Self.copyFailures(source).isEmpty, "\(Self.copyFailures(source))")
        let body = "        info.alertBody = offerNotificationBody\n"
        let mutants: [(String, String)] = [
            ("a field as the payload", source.replacingOccurrences(of: body, with: body + "        info.desiredKeys = [ReplyWire.OfferField.context.rawValue]\n")),
            ("a field as the title", source.replacingOccurrences(of: body, with: body + "        info.titleLocalizationArgs = [ReplyWire.OfferField.label.rawValue]\n")),
            ("a field as the subtitle", source.replacingOccurrences(of: body, with: body + "        info.subtitleLocalizationArgs = [ReplyWire.OfferField.context.rawValue]\n")),
            ("a mutable push", source.replacingOccurrences(of: body, with: body + "        info.shouldSendMutableContent = true\n")),
            ("the check skips the payload", source.replacingOccurrences(
                of: "info.alertBody == offerNotificationBody,\n              info.soundName == notificationSound, info.alertLocalizationKey == nil,\n              info.desiredKeys?.isEmpty ?? true, ",
                with: "info.alertBody == offerNotificationBody,\n              info.soundName == notificationSound, info.alertLocalizationKey == nil,\n              ")),
            ("the check skips a mutable push", source.replacingOccurrences(
                of: "!info.shouldSendContentAvailable\n            && !info.shouldSendMutableContent\n    }\n\n    /// The offer subscription's lookup",
                with: "!info.shouldSendContentAvailable\n    }\n\n    /// The offer subscription's lookup")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != source, "canary '\(name)' did not apply")
            #expect(!Self.copyFailures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
    }

    // MARK: Making sure of it, and removing it

    static let lookupRows: [CloudKitPromptSourceTests.LookupRow] = [
        .init(name: "found", lookup: OfferScript.found, handed: ["lookup"], exists: true),
        .init(name: "unknownItem on the subscription", lookup: PromptScript.lookupItemFailed(PromptScript.ck(.unknownItem)),
              handed: ["lookup", "save"], exists: true),
        .init(name: "unknownItem for the whole lookup", lookup: PromptScript.lookupFailed(PromptScript.ck(.unknownItem)),
              handed: ["lookup", "save"], exists: true),
        .init(name: "networkUnavailable on the subscription", lookup: PromptScript.lookupItemFailed(PromptScript.ck(.networkUnavailable)),
              handed: ["lookup"], exists: false),
        .init(name: "refused (invalidArguments)", lookup: PromptScript.lookupFailed(PromptScript.ck(.invalidArguments)),
              handed: ["lookup"], exists: false),
        .init(name: "nothing reported", lookup: PromptScript.lookupEmpty, handed: ["lookup"], exists: false),
    ]

    /// Looked up first; created only when the server has none; a lookup that
    /// failed any other way creates nothing.
    @Test(arguments: lookupRows)
    func theOfferSubscriptionIsCreatedOnlyWhenMissing(_ row: CloudKitPromptSourceTests.LookupRow) async throws {
        let database = ScriptedPromptDatabase(lookup: [row.lookup])
        #expect(await LiveReplySource(database: database).ensureSubscription() == row.exists)
        #expect(database.handed == row.handed)
        #expect(database.lookupsHanded.first?.subscriptionIDs == [ReplyWire.offerSubscriptionID])
        if row.handed.contains("save") {
            let save = try #require(database.changesHanded.first)
            #expect(save.subscriptionIDsToDelete == nil && save.subscriptionsToSave?.count == 1)
            #expect(save.subscriptionsToSave?.allSatisfy { CloudKitAlertSource.isOfferSubscription($0) } == true)
        }
    }

    /// One found under the ID in another shape is replaced.
    @Test(arguments: changedSubscriptions)
    func anOfferSubscriptionInAnotherShapeIsReplaced(_ row: CloudKitPromptSourceTests.Changed) async throws {
        let database = ScriptedPromptDatabase(lookup: [OfferScript.foundAs(row.change)])
        #expect(await LiveReplySource(database: database).ensureSubscription())
        #expect(database.handed == ["lookup", "save"])
        let save = try #require(database.changesHanded.first)
        #expect(save.subscriptionsToSave?.allSatisfy { CloudKitAlertSource.isOfferSubscription($0) } == true)
    }

    /// Gone once its deletion says so, or when it was not there; its one ID,
    /// nothing saved.
    @Test(arguments: CloudKitPromptSourceTests.removalRows)
    func aRemovalDeletesTheOfferSubscriptionAlone(_ row: CloudKitPromptSourceTests.ChangeRow) async throws {
        let database = ScriptedPromptDatabase(change: row.change)
        #expect(await LiveReplySource(database: database).removeSubscription() == row.done)
        #expect(database.handed == ["remove"])
        let removal = try #require(database.changesHanded.first)
        #expect(removal.subscriptionIDsToDelete == [ReplyWire.offerSubscriptionID])
        #expect(removal.subscriptionsToSave?.isEmpty ?? true, "nothing saved")
    }

    // MARK: The snapshot

    static let slot2: [UInt8] = Array(0x41...0x50)

    /// A record of another type as the snapshot hands it over: the asked
    /// fields it holds, under `name`.
    static func other(_ type: String, named name: String, keys: [String]) -> CKRecord {
        let record = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: CloudKitAlertSource.approvalsZoneID))
        for key in keys { record[key] = ReplyWire.wireVersion as NSNumber }
        return record
    }

    /// Every offer and status in the zone is read as a claim; every other
    /// record (a prompt, a decision, a reply, the stop, a pairing response),
    /// and an offer that is not whole, is dropped.
    @Test func aSnapshotReadsEveryClaimAndDropsTheRest() async throws {
        let offer = CloudKitReplyRecordTests.record(.offer)
        let status = CloudKitReplyRecordTests.record(.status)
        let second = CloudKitReplyRecordTests.record(.offer, name: ReplyWire.name(of: .offer(slot: Self.slot2)))
        let broken = CloudKitReplyRecordTests.record(.offer, name: ReplyWire.name(of: .offer(slot: Array(0x61...0x70)))) {
            $0.encryptedValues[Offer.signature.rawValue] = nil
        }
        let reply = try #require(CloudKitReplyRecords.makeReplyRecord(CloudKitReplyRecordTests.reply))
        let records: [CKRecord] = [
            offer, CloudKitRequestRecordTests.macRecord(), status, reply, CloudKitReplyRecords.makeStopRecord(), second, broken,
            CloudKitPromptSourceTests.other(.decision, named: ApprovalWire.decisionRecordName(for: CloudKitRequestRecordTests.id)),
            CloudKitPromptSourceTests.other(.pairingResponse, named: String(repeating: "c", count: 64)),
        ]
        let database = ScriptedPromptDatabase(snapshot: PromptScript.records(records))
        let claims = try #require(await LiveReplySource(database: database).read())
        #expect(claims.offers.map(\.slot) == [CloudKitReplyRecordTests.slot, Self.slot2])
        #expect(claims.statuses.map(\.slot) == [CloudKitReplyRecordTests.slot])
        #expect(database.handed == ["snapshot"])
    }

    @Test func anEmptyZoneOffersNothing() async throws {
        let database = ScriptedPromptDatabase(snapshot: PromptScript.records([]))
        let claims = try #require(await LiveReplySource(database: database).read())
        #expect(claims.offers.isEmpty && claims.statuses.isEmpty)
    }

    /// Any part of the read failing fails all of it: a failed read changes
    /// nothing on the board.
    @Test(arguments: CloudKitPromptSourceTests.failedReads)
    func aFailedReadReadsNothing(_ row: CloudKitPromptSourceTests.FailedRead) async {
        let database = ScriptedPromptDatabase(snapshot: row.snapshot)
        #expect(await LiveReplySource(database: database).read() == nil)
    }

    /// The read the source builds: the approvals zone from the start, every
    /// change, the offer's and the status's fields and no other.
    @Test func theSnapshotAsksForTheOffersAndTheStatussFieldsAlone() async throws {
        let database = ScriptedPromptDatabase()
        _ = await LiveReplySource(database: database).read()
        let snapshot = try #require(database.snapshotsHanded.first)
        #expect(snapshot.recordZoneIDs == [CloudKitAlertSource.approvalsZoneID])
        #expect(snapshot.fetchAllChanges)
        let zone = try #require(snapshot.configurationsByRecordZoneID?[CloudKitAlertSource.approvalsZoneID])
        #expect(zone.previousServerChangeToken == nil)
        let wire: Set<String> = Set(ReplyWire.OfferField.allCases.map(\.rawValue) + ReplyWire.StatusField.allCases.map(\.rawValue))
        #expect(Set(zone.desiredKeys ?? []) == wire)
        #expect(zone.desiredKeys?.count == wire.count, "each field once")
        #expect(snapshot.configuration.qualityOfService == .userInitiated)
    }

    /// The snapshot asks EVERY record in the approvals zone for the offer's
    /// and the status's fields, so a field another record type names alike
    /// comes down for that record too. Pinned exactly: a reply comes down as
    /// its version, its kind and its signature (never its text); a decision
    /// as its version and its signature; a prompt and a pairing response as
    /// their version; an alert shares nothing. A new overlap fails here.
    @Test func theSnapshotsFieldsOverlapOtherRecordsAsPinned() {
        let asked: Set<String> = Set(CloudKitReplyRecords.replyKeys)
        let version: String = ReplyWire.ReplyField.wireVersion.rawValue
        let signature: String = ReplyWire.ReplyField.signature.rawValue
        let rows: [(String, [String], Set<String>)] = [
            ("a reply", ReplyWire.ReplyField.allCases.map(\.rawValue), [version, ReplyWire.ReplyField.kind.rawValue, signature]),
            ("a decision", ApprovalWire.DecisionField.allCases.map(\.rawValue), [version, signature]),
            ("a prompt", ApprovalWire.PromptField.allCases.map(\.rawValue), [version]),
            ("a pairing response", ApprovalWire.PairingResponseField.allCases.map(\.rawValue), [version]),
            ("an alert", AlertWire.Field.allCases.map(\.rawValue), []),
        ]
        for (name, fields, shared) in rows {
            #expect(asked.intersection(fields) == shared, "\(name)")
        }
        #expect(!asked.contains(ReplyWire.ReplyField.text.rawValue), "a reply's text never comes down")
    }

    // MARK: The live database's admit list

    /// What the source and the two writers hand over is exactly what the
    /// live database runs, each by its own check alone.
    @Test func everyOperationTheReplyPathBuildsIsAdmitted() async throws {
        let database = ScriptedPromptDatabase(lookup: [PromptScript.lookupItemFailed(PromptScript.ck(.unknownItem))])
        let source = LiveReplySource(database: database)
        _ = await source.ensureSubscription()
        _ = await source.removeSubscription()
        _ = await source.read()
        #expect(database.handed == ["lookup", "save", "remove", "snapshot"])
        #expect(database.lookupsHanded.allSatisfy { CloudKitAlertSource.isOfferSubscriptionLookup($0) })
        #expect(database.lookupsHanded.allSatisfy { !CloudKitAlertSource.isPromptSubscriptionLookup($0) })
        #expect(database.changesHanded.count == 2)
        #expect(database.changesHanded.allSatisfy { CloudKitAlertSource.isOfferSubscriptionChange($0) })
        #expect(database.changesHanded.allSatisfy { !CloudKitAlertSource.isPromptSubscriptionChange($0) })
        #expect(database.snapshotsHanded.allSatisfy { CloudKitAlertSource.isReplySnapshot($0) })
        #expect(database.snapshotsHanded.allSatisfy { !CloudKitAlertSource.isPromptSnapshot($0) })
        let replies = ScriptedApprovalDatabase(ModifyOperationScript([.saved(0), .batchSucceeded]))
        _ = await CloudKitReplyWriter(database: replies).write(CloudKitReplyRecordTests.reply)
        _ = await CloudKitStopWriter(database: replies).stop()
        let saves = replies.submitted
        #expect(saves.count == 2)
        let reply = try #require(saves.first), stop = try #require(saves.last)
        #expect(CloudKitAlertSource.isReplyCreation(reply) && !CloudKitAlertSource.isStopCreation(reply))
        #expect(CloudKitAlertSource.isStopCreation(stop) && !CloudKitAlertSource.isReplyCreation(stop))
        for operation in saves {
            #expect(!CloudKitAlertSource.isDecisionCreation(operation) && !CloudKitAlertSource.isPairingResponseCreation(operation))
        }
    }

    /// The prompt path's operations are no reply path's: the prompts'
    /// snapshot is no reply snapshot, the prompt subscription's lookup and
    /// changes no offer subscription's.
    @Test func thePromptPathsOperationsAreNotTheReplyPaths() async {
        let database = ScriptedPromptDatabase(lookup: [PromptScript.lookupItemFailed(PromptScript.ck(.unknownItem))])
        let prompts = LivePromptSource(database: database)
        _ = await prompts.ensureSubscription()
        _ = await prompts.removeSubscription()
        _ = await prompts.snapshot()
        #expect(database.snapshotsHanded.allSatisfy { !CloudKitAlertSource.isReplySnapshot($0) })
        #expect(database.lookupsHanded.allSatisfy { !CloudKitAlertSource.isOfferSubscriptionLookup($0) })
        #expect(database.changesHanded.allSatisfy { !CloudKitAlertSource.isOfferSubscriptionChange($0) })
    }

    /// A read of anything else: another zone or more zones, no fields named
    /// (every field), the prompt's fields, a field more or fewer, a partial
    /// fetch, no configuration.
    @Test func everyOtherReplyReadIsRefused() {
        let zone = CloudKitAlertSource.approvalsZoneID
        let keys = CloudKitReplyRecords.replyKeys
        func read(_ zones: [CKRecordZone.ID], _ desired: [CKRecord.FieldKey]?, all: Bool = true) -> CKFetchRecordZoneChangesOperation {
            var configurations: [CKRecordZone.ID: CKFetchRecordZoneChangesOperation.ZoneConfiguration] = [:]
            for id in zones {
                let configuration = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
                configuration.desiredKeys = desired
                configurations[id] = configuration
            }
            let snapshot = CKFetchRecordZoneChangesOperation(recordZoneIDs: zones, configurationsByRecordZoneID: configurations)
            snapshot.fetchAllChanges = all
            return snapshot
        }
        let other = CKRecordZone.ID(zoneName: ApprovalWire.zoneName, ownerName: "_someoneElse")
        let refused: [(String, CKFetchRecordZoneChangesOperation)] = [
            ("the default zone", read([.default], keys)),
            ("another owner's approvals zone", read([other], keys)),
            ("two zones", read([zone, .default], keys)),
            ("every field (none named)", read([zone], nil)),
            ("the prompt's fields", read([zone], CloudKitAlertSource.promptKeys)),
            ("a reply's text too", read([zone], keys + [ReplyWire.ReplyField.text.rawValue])),
            ("one field fewer", read([zone], Array(keys.dropLast()))),
            ("a field twice, one missing", read([zone], Array(keys.dropLast()) + [keys[0]])),
            ("a partial fetch", read([zone], keys, all: false)),
            ("no configuration", CKFetchRecordZoneChangesOperation(recordZoneIDs: [zone], configurationsByRecordZoneID: nil)),
        ]
        #expect(CloudKitAlertSource.isReplySnapshot(read([zone], keys)), "vacuity: the right shape is admitted")
        #expect(CloudKitAlertSource.isReplySnapshot(read([zone], keys.reversed())), "in any order")
        for (name, snapshot) in refused {
            #expect(!CloudKitAlertSource.isReplySnapshot(snapshot), "\(name)")
        }
    }

    /// A lookup of anything but the offer subscription by its one ID; a
    /// change of anything but it saved as made, or it alone deleted.
    @Test func everyOtherOfferLookupAndChangeIsRefused() {
        #expect(CloudKitAlertSource.isOfferSubscriptionLookup(CKFetchSubscriptionsOperation(subscriptionIDs: [OfferScript.id])))
        for (name, lookup) in [("every subscription", CKFetchSubscriptionsOperation.fetchAllSubscriptionsOperation()),
                               ("the prompt subscription", CKFetchSubscriptionsOperation(subscriptionIDs: [PromptScript.id])),
                               ("both", CKFetchSubscriptionsOperation(subscriptionIDs: [OfferScript.id, PromptScript.id])),
                               ("none", CKFetchSubscriptionsOperation(subscriptionIDs: []))] {
            #expect(!CloudKitAlertSource.isOfferSubscriptionLookup(lookup), "\(name)")
        }
        let offer = CloudKitAlertSource.makeOfferSubscription()
        #expect(CloudKitAlertSource.isOfferSubscriptionChange(CKModifySubscriptionsOperation(subscriptionsToSave: [offer], subscriptionIDsToDelete: nil)))
        #expect(CloudKitAlertSource.isOfferSubscriptionChange(CKModifySubscriptionsOperation(subscriptionsToSave: nil,
                                                                                             subscriptionIDsToDelete: [OfferScript.id])))
        let refused: [(String, CKModifySubscriptionsOperation)] = [
            ("the prompt subscription saved", CKModifySubscriptionsOperation(subscriptionsToSave: [CloudKitAlertSource.makePromptSubscription()],
                                                                              subscriptionIDsToDelete: nil)),
            ("two saved", CKModifySubscriptionsOperation(subscriptionsToSave: [offer, CloudKitAlertSource.makeOfferSubscription()],
                                                         subscriptionIDsToDelete: nil)),
            ("the prompt subscription deleted", CKModifySubscriptionsOperation(subscriptionsToSave: nil, subscriptionIDsToDelete: [PromptScript.id])),
            ("both deleted", CKModifySubscriptionsOperation(subscriptionsToSave: nil, subscriptionIDsToDelete: [OfferScript.id, PromptScript.id])),
            ("a save beside a deletion", CKModifySubscriptionsOperation(subscriptionsToSave: [offer], subscriptionIDsToDelete: [OfferScript.id])),
            ("nothing", CKModifySubscriptionsOperation(subscriptionsToSave: nil, subscriptionIDsToDelete: nil)),
        ]
        for (name, change) in refused {
            #expect(!CloudKitAlertSource.isOfferSubscriptionChange(change), "\(name)")
        }
    }

    static func operation(_ records: [CKRecord]?, deleting ids: [CKRecord.ID]? = nil,
                          policy: CKModifyRecordsOperation.RecordSavePolicy = .ifServerRecordUnchanged) -> CKModifyRecordsOperation {
        let operation = CKModifyRecordsOperation(recordsToSave: records, recordIDsToDelete: ids)
        operation.savePolicy = policy
        return operation
    }

    /// A reply under `name` and `type` in `zone`, its fields as the writer
    /// sets them, then changed.
    static func reply(name: String? = nil, type: String = ReplyWire.RecordType.reply.rawValue, zone: CKRecordZone.ID? = nil,
                      change: (CKRecord) -> Void = { _ in }) throws -> CKRecord {
        let written = try #require(CloudKitReplyRecords.makeReplyRecord(CloudKitReplyRecordTests.reply))
        let record = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name ?? written.recordID.recordName,
                                                                      zoneID: zone ?? CloudKitAlertSource.approvalsZoneID))
        for key in written.encryptedValues.allKeys() { record.encryptedValues[key] = written.encryptedValues[key] }
        for key in written.allKeys() where !written.encryptedValues.allKeys().contains(key) { record[key] = written[key] }
        change(record)
        return record
    }

    /// Every other reply shape: a field on the wrong side (the text in the
    /// clear among them), a key more or one missing, another name, type or
    /// zone, a deletion, an overwrite, more records or none.
    @Test func everyOtherReplyShapeIsRefused() throws {
        typealias Field = ReplyWire.ReplyField
        let right = try Self.reply()
        let slot = CloudKitReplyRecordTests.slot
        let refused: [(String, CKModifyRecordsOperation)] = [
            ("the text in the clear", Self.operation([try Self.reply {
                $0.encryptedValues[Field.text.rawValue] = nil
                $0[Field.text.rawValue] = Data([0x61]) as NSData
            }])),
            ("the kind in the clear", Self.operation([try Self.reply {
                $0.encryptedValues[Field.kind.rawValue] = nil
                $0[Field.kind.rawValue] = ReplyWire.ReplyKind.text.token as NSString
            }])),
            ("the time encrypted", Self.operation([try Self.reply {
                $0[Field.decided.rawValue] = nil
                $0.encryptedValues[Field.decided.rawValue] = Date(timeIntervalSince1970: 1_800_000_000) as NSDate
            }])),
            ("a key more", Self.operation([try Self.reply { $0["label"] = Data([0x61]) as NSData }])),
            ("an encrypted key more", Self.operation([try Self.reply { $0.encryptedValues["context"] = Data([0x61]) as NSData }])),
            ("the signature missing", Self.operation([try Self.reply { $0.encryptedValues[Field.signature.rawValue] = nil }])),
            ("an offer's name", Self.operation([try Self.reply(name: ReplyWire.name(of: .offer(slot: slot)))])),
            ("a status's name", Self.operation([try Self.reply(name: ReplyWire.name(of: .status(slot: slot)))])),
            ("the stop's name", Self.operation([try Self.reply(name: ReplyWire.remoteStopName)])),
            ("another type", Self.operation([try Self.reply(type: ReplyWire.RecordType.status.rawValue)])),
            ("the default zone", Self.operation([try Self.reply(zone: .default)])),
            ("a deletion beside it", Self.operation([right], deleting: [CloudKitReplyRecords.makeStopRecord().recordID])),
            ("an overwrite (all keys)", Self.operation([right], policy: .allKeys)),
            ("an overwrite (changed keys)", Self.operation([right], policy: .changedKeys)),
            ("two replies", Self.operation([right, try Self.reply()])),
            ("no record", Self.operation([])),
        ]
        #expect(CloudKitAlertSource.isReplyCreation(Self.operation([right])), "vacuity: the right shape is admitted")
        for (name, candidate) in refused {
            #expect(!CloudKitAlertSource.isReplyCreation(candidate), "\(name)")
        }
    }

    /// Every other stop shape: a field on either side, another name, type or
    /// zone, a deletion, an overwrite, two records.
    @Test func everyOtherStopShapeIsRefused() {
        func stop(name: String = ReplyWire.remoteStopName, type: String = ReplyWire.RecordType.remoteStop.rawValue,
                  zone: CKRecordZone.ID = CloudKitAlertSource.approvalsZoneID, change: (CKRecord) -> Void = { _ in }) -> CKRecord {
            let record = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: zone))
            change(record)
            return record
        }
        let right = CloudKitReplyRecords.makeStopRecord()
        let refused: [(String, CKModifyRecordsOperation)] = [
            ("a field in the clear", Self.operation([stop { $0[ReplyWire.ReplyField.wireVersion.rawValue] = 1 as NSNumber }])),
            ("an encrypted field", Self.operation([stop { $0.encryptedValues["note"] = "x" as NSString }])),
            ("an offer's name", Self.operation([stop(name: ReplyWire.name(of: .offer(slot: CloudKitReplyRecordTests.slot)) ?? "")])),
            ("the name in another case", Self.operation([stop(name: "Remote-Stop")])),
            ("another type", Self.operation([stop(type: ReplyWire.RecordType.reply.rawValue)])),
            ("the default zone", Self.operation([stop(zone: .default)])),
            ("a deletion beside it", Self.operation([right], deleting: [right.recordID])),
            ("an overwrite (all keys)", Self.operation([right], policy: .allKeys)),
            ("an overwrite (changed keys)", Self.operation([right], policy: .changedKeys)),
            ("two stops", Self.operation([right, CloudKitReplyRecords.makeStopRecord()])),
        ]
        #expect(CloudKitAlertSource.isStopCreation(Self.operation([right])), "vacuity: the right shape is admitted")
        for (name, candidate) in refused {
            #expect(!CloudKitAlertSource.isStopCreation(candidate), "\(name)")
        }
    }

    /// No check of the live database admits the stop's deletion, or any
    /// record's: a deletion alone, of the stop or a reply, is refused by
    /// every record check, and a refusal never runs.
    @Test func noCheckAdmitsTheStopsDeletion() async throws {
        let stop = CloudKitReplyRecords.makeStopRecord().recordID
        let reply = try Self.reply().recordID
        for deletion in [Self.operation(nil, deleting: [stop]), Self.operation([], deleting: [stop]), Self.operation(nil, deleting: [reply])] {
            #expect(!CloudKitAlertSource.isStopCreation(deletion) && !CloudKitAlertSource.isReplyCreation(deletion))
            #expect(!CloudKitAlertSource.isDecisionCreation(deletion) && !CloudKitAlertSource.isPairingResponseCreation(deletion))
        }
    }

    /// A refusal, as the live database makes it: never run, its own result
    /// block told `invalidArguments`. The source reads a closed failure each
    /// time and never hangs; the writers read failed, never may-have-landed.
    @Test func aRefusalIsAClosedFailureToTheReplyPath() async {
        let database = RefusingApprovalDatabase()
        let source = LiveReplySource(database: database)
        #expect(await source.ensureSubscription() == false)
        #expect(await source.removeSubscription() == false)
        #expect(await source.read() == nil)
        #expect(await CloudKitReplyWriter(database: database).write(CloudKitReplyRecordTests.reply) == .failed)
        #expect(await CloudKitStopWriter(database: database).stop() == .failed)
        #expect(database.refused == 5, "the lookup, the removal, the read and the two saves; nothing saved after a refused lookup")
    }

    // MARK: The offer push

    static func offerPush(recordName: String? = ReplyWire.name(of: .offer(slot: CloudKitReplyRecordTests.slot)),
                          subscriptionID: String = ReplyWire.offerSubscriptionID,
                          zoneName: String = ReplyWire.zoneName) -> [AnyHashable: Any] {
        CloudKitAlertSourceTests.pushPayload(recordName: recordName, subscriptionID: subscriptionID, zoneName: zoneName)
    }

    /// Only the offer subscription's push for an offer's record in the
    /// approvals zone is an offer push; it names no prompt and no alert, and
    /// neither of theirs is an offer push.
    @Test func onlyTheOfferSubscriptionsPushIsAnOfferPush() {
        #expect(CloudKitAlertSource.isOfferPush(Self.offerPush()))
        #expect(CloudKitAlertSource.pushedPromptID(in: Self.offerPush()) == nil)
        #expect(CloudKitAlertSource.pushedRecordName(in: Self.offerPush()) == nil)
        let slot = CloudKitReplyRecordTests.slot
        let others: [(String, [AnyHashable: Any])] = [
            ("the prompt subscription's", Self.offerPush(subscriptionID: ApprovalWire.promptSubscriptionID)),
            ("the alert subscription's", Self.offerPush(subscriptionID: AlertWire.subscriptionID)),
            ("the default zone", Self.offerPush(zoneName: CKRecordZone.ID.defaultZoneName)),
            ("a status's name", Self.offerPush(recordName: ReplyWire.name(of: .status(slot: slot)))),
            ("a reply's name", Self.offerPush(recordName: ReplyWire.name(of: .reply(slot: slot)))),
            ("the stop's name", Self.offerPush(recordName: ReplyWire.remoteStopName)),
            ("no name", Self.offerPush(recordName: nil)),
            ("an alert", CloudKitAlertSourceTests.pushPayload()),
            ("not CloudKit", ["aps": ["alert": "not CloudKit"]]),
        ]
        for (name, push) in others {
            #expect(!CloudKitAlertSource.isOfferPush(push), "\(name)")
        }
    }
}
