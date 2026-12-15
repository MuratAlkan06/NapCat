/// The phone's live reply source (F4.1, #368): the reply snapshot and the
/// offer push subscription, each one operation built in a CloudKit file and
/// handed to the approvals database, which runs only what its admit list
/// allows (`LiveCloudKitApprovalDatabase`).
///
/// It is built once per launch, at the one live site that builds the board
/// (`RequestInbox.liveReplies`), over the same live approvals database the
/// inbox and the pairing use. The board reads it only while the phone's
/// Replies switch takes effect (`RepliesSwitch`).
struct LiveReplySource: ReplySource, ReplyPushes {
    let database: any CloudKitApprovalDatabase

    func read() async -> ReplyClaims? {
        await withCheckedContinuation { continuation in
            database.submit(CloudKitReplyRecords.makeReplySnapshot { continuation.resume(returning: $0) })
        }
    }

    /// Looked up first; created only when the lookup found it missing, so a
    /// second ensure saves nothing. A lookup that failed creates nothing.
    func ensureSubscription() async -> Bool {
        let lookup: CloudKitAlertSource.SubscriptionLookup = await withCheckedContinuation { continuation in
            database.submit(CloudKitAlertSource.makeOfferSubscriptionLookup { continuation.resume(returning: $0) })
        }
        guard lookup == .missing else { return lookup == .found }
        return await withCheckedContinuation { continuation in
            database.submit(CloudKitAlertSource.makeOfferSubscriptionSave { continuation.resume(returning: $0) })
        }
    }

    func removeSubscription() async -> Bool {
        await withCheckedContinuation { continuation in
            database.submit(CloudKitAlertSource.makeOfferSubscriptionRemoval { continuation.resume(returning: $0) })
        }
    }
}
