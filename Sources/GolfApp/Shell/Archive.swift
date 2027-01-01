import Foundation

/// JSON files of the app. The first car keeps the folder it always had, every other car owns a folder with the same shape.
@MainActor enum Archive {
    /// GOLFIV_DATA points the checks to a disposable folder.
    nonisolated static let root =
        ProcessInfo.processInfo.environment["GOLFIV_DATA"].map { URL(filePath: $0, directoryHint: .isDirectory) }
        ?? URL.applicationSupportDirectory.appending(path: "GolfIV", directoryHint: .isDirectory)
    nonisolated static func folder(_ car: String?) -> URL {
        car.map { root.appending(path: "voitures/" + $0, directoryHint: .isDirectory) } ?? root
    }
    /// Folder of the car on screen.
    static var car: String?
    static var directory: URL { folder(car) }

    /// Files that could not be read when the car opened.
    private(set) static var damaged = [String]()
    /// Damaged and impossible to copy, so never written.
    private static var locked = Set<URL>()
    static func forget() { damaged = [] }

    static func load<T: Decodable>(_ type: T.Type, _ name: String, in folder: URL? = nil) -> T? {
        let folder = folder ?? directory
        let file = folder.appending(path: name + ".json")
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        if let data = try? Data(contentsOf: file), let value = try? JSONDecoder().decode(type, from: data) { return value }
        // The next save would overwrite it: the original steps aside first.
        let stamp = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        damaged.append(name + ".json")
        do { try FileManager.default.copyItem(at: file, to: folder.appending(path: "\(name)-illisible-\(stamp).json")) } catch { locked.insert(file) }
        return nil
    }
    static func store<T: Encodable>(_ value: T, _ name: String, in folder: URL? = nil) throws {
        let folder = folder ?? directory
        let file = folder.appending(path: name + ".json")
        guard !locked.contains(file) else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}
