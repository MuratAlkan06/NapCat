import Darwin
import Dispatch
import NapCatLink
import NapCatSeam
import os

// F4 replies: `napcat-link`, the reply link's helper (design:
// design/remote-approvals.md). It relays lines between the session's side,
// on its stdin and stdout, and the reply socket; every decision is in
// NapCatLink. It takes no argument, reads no environment and no
// configuration, holds no key and makes no network call. Nothing in the app
// starts it.
//
// Descriptor 2 points at /dev/null before anything else: the helper writes
// nothing to its error stream. It logs at most one line, the closed code its
// link ended with, and nothing of what crossed the link.
if dup2(open("/dev/null", O_WRONLY), STDERR_FILENO) != STDERR_FILENO { exit(1) }
LinkShell(system: LinkSystem(
    ownPath: LinkSystem.runningImagePath, home: SeamPaths.homeDirectory, workingDirectory: LinkSystem.currentDirectory,
    peerReader: SeamSocket.peer(of:), clock: LinkSystem.continuousNanoseconds, input: STDIN_FILENO, output: STDOUT_FILENO,
    errorStream: STDERR_FILENO, frameTimeout: LinkShell.frameTimeout, queue: DispatchQueue(label: "link"),
    note: { Logger(subsystem: "com.muratalkan.napcat", category: "link").notice("\($0.code, privacy: .public)") },
    exit: { exit($0.status) }
)).start()
dispatchMain()
