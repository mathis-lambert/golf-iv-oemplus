import CryptoKit
import Darwin
import Foundation

/// A snapshot contains a manifest and a "donnees" directory. Paths are derived locally,
/// never taken from an imported manifest. Only application-owned records are exported.
public struct WorkshopArchive: Sendable {
    public struct Snapshot: Sendable, Identifiable {
        public var id: UUID { manifest.id }
        public var created: Date { manifest.created }
        public var preferences: Data { manifest.preferences }
        public var size: Int64 { manifest.items.reduce(0) { $0 + Int64($1.bytes) } }
        public let records: [String: Data]
        public let service: ServiceLog
        public let drives: Int
        fileprivate let manifest: Manifest
    }

    public enum Failure: LocalizedError, Equatable, Sendable {
        case invalid(String)
        case localDamage(String)
        case modified
        case destination
        public var errorDescription: String? {
            switch self {
            case .invalid(let file): "Fichier absent, non valide ou incompatible · " + file
            case .localDamage(let reason): "La copie de secours ne peut pas être validée. " + reason
            case .modified: "Données modifiées ou manquantes. Vérifie à nouveau la sauvegarde."
            case .destination: "Choisis un nouveau dossier distinct des données actives."
            }
        }
    }

    fileprivate struct Item: Codable, Equatable, Sendable {
        let path: String
        let bytes: Int
        let digest: Data
        init(_ file: String, data: Data) {
            path = file
            bytes = data.count
            digest = Data(SHA256.hash(data: data))
        }
    }

    fileprivate struct Manifest: Codable, Equatable, Sendable {
        let version: Int
        let id: UUID
        let created: Date
        let preferences: Data
        let checksum: Data
        let items: [Item]
    }

    public let directory: URL
    /// Outside the data of every car.
    public let recoveries: URL
    private var fm: FileManager { .default }
    private let recordNames = [
        "garage.json", "projet.json", "codage-simulation.json", "rapports.json", "banc.json",
        "evolutions.json", "entretien.json", "profil.json", "calculateurs.json", "mesures.json", "reparations.json",
    ]
    private let manifestName = "sauvegarde.json"
    private let payload = "donnees"
    /// Originals of the engine control unit, named by their digest, and the work done on them.
    public static let maps = "cartographie"
    private let maxManifest = 8 * 1_024 * 1_024

    public init(directory: URL, recoveries: URL? = nil) {
        self.directory = directory
        self.recoveries = recoveries ?? directory.deletingLastPathComponent().appending(path: "GolfIV-Sauvegardes", directoryHint: .isDirectory)
    }

    /// The app validates its own record types. Drive sessions and the book are checked here.
    public typealias Check = @Sendable (_ records: [String: Data], _ preferences: Data) throws -> Void

    @discardableResult
    public func export(to destination: URL, preferences: Data, check: Check) throws -> Snapshot {
        try separate(destination)
        guard try !exists(destination) else { throw Failure.destination }
        let parent = destination.deletingLastPathComponent()
        try folder(parent)
        if try exists(directory) {
            // Resolve aliases of the existing parent even when the new leaf does not yet exist.
            var relation = FileManager.URLRelationship.other
            try fm.getRelationship(&relation, ofDirectoryAt: directory, toItemAt: parent)
            guard relation == .other else { throw Failure.destination }
        }
        let staged = parent.appending(path: ".golf-export-" + UUID().uuidString)
        let data = staged.appending(path: payload)
        try make(staged)
        defer { try? fm.removeItem(at: staged) }
        let head = newManifest(preferences)
        let original = try inventory(directory, header: head, copyTo: data, check: check)
        try write(original.manifest, at: staged)
        let saved = try inspect(staged, check: check)
        guard saved.manifest == original.manifest else { throw Failure.modified }
        try fm.moveItem(at: staged, to: destination)
        return saved
    }

    public func inspect(_ url: URL, check: Check) throws -> Snapshot {
        try folder(url)
        let bytes = try read(url.appending(path: manifestName), max: maxManifest)
        let header = try JSONDecoder().decode(Manifest.self, from: bytes)
        guard header.version == 1, header.created.timeIntervalSince1970 > 0,
            header.created.timeIntervalSince1970 < 7_258_118_400,
            Data(SHA256.hash(data: header.preferences)) == header.checksum
        else {
            throw Failure.invalid(manifestName)
        }
        let data = url.appending(path: payload)
        try folder(data)
        let snapshot = try inventory(data, header: header, check: check)
        guard snapshot.manifest == header else { throw Failure.modified }
        return snapshot
    }

    /// Validate the copied payload again, then atomically exchange directories on macOS.
    /// The exact former directory becomes the local recovery copy, with its own preferences.
    @discardableResult
    public func restore(
        from source: URL, approved: Snapshot, localPreferences: Data, check: Check,
        allowRawRecovery: Bool = false
    ) throws -> URL {
        try separate(source)
        let verified = try inspect(source, check: check)
        guard verified.manifest == approved.manifest else { throw Failure.modified }
        try make(directory)
        try checkLocalTree()
        let old: Snapshot?
        do {
            old = try inventory(directory, header: newManifest(localPreferences), check: check)
        } catch {
            guard allowRawRecovery else { throw Failure.localDamage(error.localizedDescription) }
            old = nil
        }
        try make(recoveries)
        let date = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let prefix = old == nil ? "Copie brute - " : ""
        let rescue = recoveries.appending(path: prefix + date + "-" + UUID().uuidString.prefix(8))
        let candidate = rescue.appending(path: payload)
        guard try !exists(rescue) else { throw Failure.destination }
        try make(rescue)
        var exchanged = false
        defer { if !exchanged { try? fm.removeItem(at: rescue) } }
        if let old {
            try write(old.manifest, at: rescue)
        } else {
            // Never present a damaged directory as a verified, restorable snapshot.
            try localPreferences.write(
                to: rescue.appending(path: "preferences.json"), options: .withoutOverwriting)
        }
        let staged = try inventory(
            source.appending(path: payload), header: approved.manifest, copyTo: candidate, check: check)
        guard staged.manifest == approved.manifest else { throw Failure.modified }

        // Retain unrelated local files and older service recovery folders only on this Mac.
        let managed = Set(recordNames + ["roulages", "justificatifs", Self.maps])
        for url in try children(directory) where !managed.contains(url.lastPathComponent) {
            try fm.copyItem(at: url, to: candidate.appending(path: url.lastPathComponent))
        }
        let ready = try inventory(candidate, header: approved.manifest, check: check)
        guard ready.manifest == approved.manifest else { throw Failure.modified }
        try checkLocalTree()
        if let old {
            let current = try inventory(directory, header: old.manifest, check: check)
            guard current.manifest == old.manifest else { throw Failure.modified }
        }
        guard renamex_np(directory.path, candidate.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        exchanged = true
        return rescue
    }

    // Local auxiliary files travel through the directory swap. Reject links and special files,
    // including in old service snapshots, even if a damaged book cannot be decoded.
    private func checkLocalTree() throws {
        var pending = [directory]
        while let root = pending.popLast() {
            try folder(root)
            for url in try children(root) {
                switch try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType {
                case .typeDirectory: pending.append(url)
                case .typeRegular: continue
                default: throw Failure.invalid(url.lastPathComponent)
                }
            }
        }
    }

    private func newManifest(_ preferences: Data) -> Manifest {
        Manifest(
            version: 1, id: UUID(), created: Date(), preferences: preferences,
            checksum: Data(SHA256.hash(data: preferences)), items: [])
    }

    private func write(_ manifest: Manifest, at folder: URL) throws {
        let bytes = try JSONEncoder().encode(manifest)
        guard bytes.count <= maxManifest else { throw Failure.invalid(manifestName) }
        try bytes.write(to: folder.appending(path: manifestName), options: .withoutOverwriting)
    }

    private func inventory(_ root: URL, header: Manifest, copyTo target: URL? = nil, check: Check) throws
        -> Snapshot
    {
        var items: [Item] = []
        var records: [String: Data] = [:]
        var service = ServiceLog()
        var drives = 0
        if let target { try make(target) }
        if try exists(root) {
            try folder(root)
            func include(_ path: String, _ bytes: Data) throws {
                items.append(Item(path, data: bytes))
                if let target {
                    try bytes.write(to: target.appending(path: path), options: .withoutOverwriting)
                }
            }
            for name in recordNames {
                let url = root.appending(path: name)
                guard try exists(url) else { continue }
                let limit = name == "entretien.json" ? ServiceFiles.maxJSONBytes : 32 * 1_024 * 1_024
                let bytes = try read(url, max: limit)
                records[name] = bytes
                try include(name, bytes)
            }
            if let bytes = records["entretien.json"] {
                let book = ServiceFiles(directory: root)
                service = try ServiceFiles.decode(bytes)
                if let target, !service.attachments.isEmpty {
                    try make(target.appending(path: "justificatifs"))
                }
                for receipt in service.attachments {
                    let path = "justificatifs/" + receipt.filename
                    try include(path, book.verifiedBytes(for: receipt))
                }
            }
            let runs = root.appending(path: "roulages")
            if try exists(runs) {
                try folder(runs)
                if let target { try make(target.appending(path: "roulages")) }
                for url in try children(runs) where url.pathExtension == "jsonl" {
                    try DriveArchive.validate(file: url)
                    try include("roulages/" + url.lastPathComponent, read(url, max: 48_000_000))
                    drives += 1
                }
            }
            let maps = root.appending(path: Self.maps)
            if try exists(maps) {
                try folder(maps)
                if let target { try make(target.appending(path: Self.maps)) }
                for url in try children(maps) where ["bin", "json"].contains(url.pathExtension) {
                    let bytes = try read(url, max: 32 * 1_024 * 1_024), path = Self.maps + "/" + url.lastPathComponent
                    if url.pathExtension == "json" {
                        records[path] = bytes
                    } else if SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() + ".bin" != url.lastPathComponent {
                        throw Failure.invalid(url.lastPathComponent)
                    }
                    try include(path, bytes)
                }
            }
        }
        try check(records, header.preferences)
        let manifest = Manifest(
            version: 1, id: header.id, created: header.created,
            preferences: header.preferences, checksum: header.checksum,
            items: items.sorted { $0.path < $1.path })
        return Snapshot(records: records, service: service, drives: drives, manifest: manifest)
    }

    private func exists(_ url: URL) throws -> Bool {
        guard url.isFileURL else { throw Failure.invalid(url.lastPathComponent) }
        do {
            _ = try fm.attributesOfItem(atPath: url.path)
            return true
        } catch CocoaError.fileReadNoSuchFile { return false }
    }

    private func children(_ url: URL) throws -> [URL] {
        try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
    }

    private func folder(_ url: URL) throws {
        guard url.isFileURL,
            try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory
        else { throw Failure.invalid(url.lastPathComponent) }
    }

    private func make(_ url: URL) throws {
        if try !exists(url) { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
        try folder(url)
    }

    private func separate(_ url: URL) throws {
        guard url.isFileURL, directory.isFileURL else { throw Failure.destination }
        let local = directory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let other = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        guard !other.starts(with: local), !local.starts(with: other)
        else { throw Failure.destination }
    }

    private func read(_ url: URL, max: Int) throws -> Data {
        guard url.isFileURL,
            try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular
        else { throw Failure.invalid(url.lastPathComponent) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: max + 1), data.count <= max else {
            throw Failure.invalid(url.lastPathComponent)
        }
        return data
    }
}
