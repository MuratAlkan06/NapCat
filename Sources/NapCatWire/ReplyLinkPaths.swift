// NapCatWire — F4 replies: the name of the reply link's socket (issue #379).
// Design: design/remote-approvals.md.
//
// Constants ONLY: one name, the socket file's, in the target every other
// target links, so the name has one definition. It names a file alone: no
// folder, no home. No imports, no I/O. NapCat's own names on the never-sent
// floor hold the same name, so a prompt that holds it is never sent;
// ApprovalFloorTests keeps the two equal, and the literal on those two lines
// of the Mac's sources alone.

/// The reply link's socket.
public enum ReplyLinkPaths {
    /// The socket's file name.
    public static let socketName = "replies.sock"
}
