import Foundation

/// One book per directory. The JSON file commits last, after immutable receipts are available.
/// Other application data in the directory (e.g. diagnostic reports) is never traversed.
public struct ServiceFiles: Sendable {
    public let directory: URL
    private var metadata: URL { directory.appending(path: "entretien.json") }
    private var documents: URL { directory.appending(path: "justificatifs", directoryHint: .isDirectory) }
    public var snapshots: URL {
        directory.appending(path: "sauvegardes-entretien", directoryHint: .isDirectory)
    }
    static let maxJSONBytes = 16 * 1_024 * 1_024
    private var fm: FileManager { .default }

    public init(directory: URL) { self.directory = directory }

    /// The home screen only needs metadata, so don't hash years of receipts on launch.
    public func load() throws -> ServiceLog {
        guard try exists(directory) else { return ServiceLog() }
        try checkFolder(directory)
        guard try exists(metadata) else { return ServiceLog() }
        return try Self.decode(read(metadata, limit: Self.maxJSONBytes))
    }

    static func decode(_ bytes: Data) throws -> ServiceLog {
        let log = try JSONDecoder().decode(ServiceLog.self, from: bytes)
        try log.check()
        return log
    }

    /// A valid export must actually contain the index, including for an empty book.
    public func validate() throws -> ServiceLog {
        guard try exists(metadata) else {
            throw ServiceError.invalid("Ce dossier ne contient pas de fichier entretien.json.")
        }
        let log = try load()
        for attachment in log.attachments { _ = try verifiedURL(for: attachment) }
        return log
    }

    public func verifiedURL(for attachment: ServiceAttachment) throws -> URL {
        _ = try verifiedBytes(for: attachment)
        return documents.appending(path: attachment.filename)
    }

    func verifiedBytes(for attachment: ServiceAttachment) throws -> Data {
        try checkFolder(directory)
        try checkFolder(documents)
        let url = documents.appending(path: attachment.filename)
        let bytes = try read(url, limit: ServiceAttachment.maxBytes)
        try attachment.verify(bytes)
        return bytes
    }

    /// Refuse to overwrite an externally changed book or accept injected attachment references.
    @discardableResult
    public func save(
        _ proposed: ServiceLog, against previous: ServiceLog, adding files: [URL] = [], to id: UUID? = nil
    ) throws -> ServiceLog {
        guard try load() == previous else { throw ServiceError.changed }
        try proposed.check()
        let known = Dictionary(uniqueKeysWithValues: previous.attachments.map { ($0.id, $0) })
        guard proposed.attachments.allSatisfy({ known[$0.id] == $0 }) else {
            throw ServiceError.invalid("Justificatif absent du carnet d’origine.")
        }
        try checkFolder(directory, create: true)
        var log = proposed
        if !files.isEmpty {
            guard let index = log.entries.firstIndex(where: { $0.id == id }) else {
                throw ServiceError.invalid("Intervention introuvable pour ces justificatifs.")
            }
            try checkFolder(documents, create: true)
            var copied: [URL] = []
            do {
                for url in files {
                    let bytes = try read(url, limit: ServiceAttachment.maxBytes)
                    let document = try ServiceAttachment(name: url.lastPathComponent, data: bytes)
                    guard !log.entries[index].attachments.contains(where: { $0.sha256 == document.sha256 })
                    else {
                        throw ServiceError.invalid(
                            "« \(document.name) » est déjà joint à cette intervention.")
                    }
                    let target = documents.appending(path: document.filename)
                    try bytes.write(to: target, options: .withoutOverwriting)
                    copied.append(target)
                    log.entries[index].attachments.append(document)
                }
                try commit(log, against: previous)
            } catch {
                // Only files created by this failed attempt, never the originals.
                for url in copied { try? fm.removeItem(at: url) }
                throw error
            }
        } else {
            try commit(log, against: previous)
        }
        return log
    }

    private func commit(_ log: ServiceLog, against previous: ServiceLog?) throws {
        try log.check()
        let encoded = try JSONEncoder().encode(log)
        guard encoded.count <= Self.maxJSONBytes else {
            throw ServiceError.invalid("Carnet trop volumineux.")
        }
        if let previous, try load() != previous { throw ServiceError.changed }
        try encoded.write(to: metadata, options: .atomic)
    }

    /// Publishes a new self-contained folder only after all referenced files pass validation.
    public func backup(to destination: URL) throws {
        let log = try load()
        if try exists(directory) {
            var relation = FileManager.URLRelationship.other
            try fm.getRelationship(
                &relation, ofDirectoryAt: directory, toItemAt: destination.deletingLastPathComponent())
            guard relation == .other else {
                throw ServiceError.invalid("Choisis une destination extérieure au dossier actif.")
            }
        }
        try stage(to: destination) { copy in
            try copy.copyReceipts(log, from: self)
            try copy.commit(log, against: nil)
            _ = try copy.validate()
        }
    }

    /// Only the service book is replaced. Its previous version stays available for local recovery.
    /// When supplied, 'preview' pins the user's confirmation to the selected snapshot.
    @discardableResult
    public func restore(from source: URL, preview: ServiceLog? = nil) throws -> ServiceLog {
        let copy = ServiceFiles(directory: source)
        let log = try copy.validate()
        if let preview, log != preview { throw ServiceError.changed }
        if try exists(directory) {
            var relation = FileManager.URLRelationship.other
            try fm.getRelationship(&relation, ofDirectoryAt: directory, toItemAt: source)
            guard relation != .same else {
                throw ServiceError.invalid("Choisis une sauvegarde distincte du dossier actif.")
            }
        }
        try checkFolder(directory, create: true)
        let hasBook = try exists(metadata)
        let hasDocuments = try exists(documents)
        if hasBook || hasDocuments {
            if let current = try? load() {
                // Never overwrite a referenced receipt before the metadata commit.
                // A missing or unreadable copy can still be repaired from the same receipt.
                let known = Dictionary(uniqueKeysWithValues: current.attachments.map { ($0.id, $0) })
                for receipt in log.attachments {
                    if let original = known[receipt.id], original.sha256 != receipt.sha256 {
                        throw ServiceError.invalid("Conflit entre deux versions du même justificatif.")
                    }
                }
            }
            try checkFolder(snapshots, create: true)
            let stamp = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
            let target = snapshots.appending(path: stamp + "-" + UUID().uuidString.prefix(8))
            // Retain original bytes even for a damaged local book. Never follow links.
            try stage(to: target) { destination in
                if hasBook { try copyRegular(metadata, to: destination.metadata) }
                if hasDocuments {
                    try checkFolder(documents)
                    try checkFolder(destination.documents, create: true)
                    for item in try fm.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil) {
                        try copyRegular(
                            item, to: destination.documents.appending(path: item.lastPathComponent))
                    }
                }
            }
        }
        try copyReceipts(log, from: copy)
        try commit(log, against: nil)
        return log
    }

    private func stage(to destination: URL, write: (ServiceFiles) throws -> Void) throws {
        guard try !exists(destination) else { throw ServiceError.invalid("Ce dossier existe déjà.") }
        let parent = destination.deletingLastPathComponent()
        try checkFolder(parent)
        let stage = parent.appending(path: ".carnet-" + UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        do {
            try write(ServiceFiles(directory: stage))
            try fm.moveItem(at: stage, to: destination)
        } catch {
            try? fm.removeItem(at: stage)
            throw error
        }
    }

    private func copyReceipts(_ log: ServiceLog, from source: ServiceFiles) throws {
        guard !log.attachments.isEmpty else { return }
        try checkFolder(documents, create: true)
        for receipt in log.attachments {
            let target = documents.appending(path: receipt.filename)
            let bytes = try source.verifiedBytes(for: receipt)
            if try exists(target) {
                try checkRegular(target)
                if (try? verifiedURL(for: receipt)) != nil { continue }
            }
            try bytes.write(to: target, options: .atomic)
        }
    }

    private func exists(_ url: URL) throws -> Bool {
        guard url.isFileURL else { throw ServiceError.invalid("Sélectionne un dossier ou fichier local.") }
        do {
            _ = try fm.attributesOfItem(atPath: url.path)
            return true
        } catch CocoaError.fileReadNoSuchFile { return false }
    }

    private func checkFolder(_ url: URL, create: Bool = false) throws {
        if create, try !exists(url) { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard url.isFileURL, values.isDirectory == true, values.isSymbolicLink != true else {
            throw ServiceError.invalid(
                "Le dossier « \(url.lastPathComponent) » doit être local et sans lien symbolique.")
        }
    }

    private func checkRegular(_ url: URL) throws {
        guard url.isFileURL else { throw ServiceError.invalid("Fichier local requis.") }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw ServiceError.invalid("Fichier ou lien non pris en charge dans le carnet.")
        }
    }

    private func copyRegular(_ item: URL, to destination: URL) throws {
        try checkRegular(item)
        try fm.copyItem(at: item, to: destination)
    }

    private func read(_ url: URL, limit: Int) throws -> Data {
        try checkRegular(url)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else {
            throw ServiceError.invalid("Fichier vide ou supérieur à \(limit / (1024 * 1024)) Mo.")
        }
        return data
    }
}
