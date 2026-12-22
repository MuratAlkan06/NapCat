import NapCatSeam
import NapCatWire

// NapCatLink — F4 replies: the fixed places of the reply link's last hop.
// Design: design/remote-approvals.md.
//
// Constants only, each defined once, here. The helper acts only when the
// kernel's path of its own running image is its own canonical form and
// equals `helper`, byte for byte: a copy anywhere else ends before it reads
// a frame. NapCat is accepted at one place alone,
// `/Applications/NapCat.app`, and every other place below is inside it. The
// reply socket's own name is the wire target's, read by its name.

/// Where the reply link's last hop lives.
public enum LinkPaths {
    /// The one place NapCat's bundle is accepted from.
    public static let app = "/Applications/NapCat.app"
    /// The link helper inside the bundle: the only path it acts from.
    public static let helper = app + "/Contents/MacOS/napcat-link"
    /// The local marketplace folder inside the bundle.
    public static let marketplaceRoot = app + "/Contents/Resources/claude"
    /// The plugin folder inside the marketplace folder.
    public static let pluginRoot = marketplaceRoot + "/plugins/napcat"
    /// The file whose presence arms replies, relative to the user's home.
    /// Nothing in this target creates it.
    public static let armedFileRelativePath = SeamPaths.directoryRelativePath + "/napcat-reply-armed"

    /// The reply socket under `home`: the seam's folder and the reply
    /// link's socket name.
    public static func socketPath(home: String) -> String {
        home + "/" + SeamPaths.directoryRelativePath + "/" + ReplyLinkPaths.socketName
    }
}
