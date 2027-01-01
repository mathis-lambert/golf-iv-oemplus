import Foundation

/// The golfiv command shipped inside the app, linked where terminals look for it.
enum TerminalCommand {
    enum State: Equatable { case ready, taken, absent, failed(String) }
    static let link = URL.homeDirectory.appending(path: ".local/bin/golfiv")
    private static let inside = "Contents/Helpers/golfiv"

    /// Refreshes the link at each launch, so that it follows an app that was moved or updated.
    /// A file that does not come from Golf IV is never replaced.
    @discardableResult static func install(from bundle: URL = Bundle.main.bundleURL, to link: URL = link) -> State {
        let files = FileManager.default, tool = bundle.appending(path: inside)
        // Built without its bundle, or run by the system from a temporary copy that will vanish.
        guard files.isExecutableFile(atPath: tool.path), !bundle.path.contains("/AppTranslocation/") else { return .absent }
        let known = try? files.destinationOfSymbolicLink(atPath: link.path)
        if known == tool.path { return .ready }
        if known == nil, files.fileExists(atPath: link.path) { return .taken }
        if let known, !known.hasSuffix(".app/" + inside) { return .taken }
        do {
            try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            if known != nil { try files.removeItem(at: link) }
            try files.createSymbolicLink(at: link, withDestinationURL: tool)
            return .ready
        } catch { return .failed(error.localizedDescription) }
    }
    static func remove(_ link: URL = link) {
        if let known = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path), known.hasSuffix(".app/" + inside) { try? FileManager.default.removeItem(at: link) }
    }
}
