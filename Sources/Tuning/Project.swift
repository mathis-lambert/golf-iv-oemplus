import Foundation

/// One modified cell, in raw words.
public struct CellChange: Hashable, Codable, Sendable {
    public let address: Int
    public let old: Int16
    public let new: Int16
    public init(address: Int, old: Int16, new: Int16) {
        self.address = address
        self.old = old
        self.new = new
    }
}

/// A named state of the calibration, always described from the original.
public struct Revision: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public let date: Date
    public var note: String
    public let parent: UUID?
    /// Every cell that differs from the original, not from the parent.
    public let changes: [CellChange]

    public init(
        id: UUID = UUID(), name: String, date: Date = Date(), note: String = "", parent: UUID? = nil, changes: [CellChange]
    ) {
        self.id = id
        self.name = name
        self.date = date
        self.note = note
        self.parent = parent
        self.changes = changes
    }
}

public enum ProjectError: Error, Equatable, Sendable, LocalizedError {
    case unsupportedFormat(Int)
    case wrongOriginal
    case readOnly(String)
    case unknownCell(Int)
    case lockedMap(String)
    case duplicateCell(Int)
    case wrongOldValue(Int)
    case implausible(String)
    case unknownParent
    case duplicateRevision
    case readingsDiffer
    case sameFile

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "Ce projet vient d’une version plus récente de l’app."
        case .wrongOriginal: "Ce projet a été fait sur un autre fichier d’origine. Ouvre le bon fichier : rien n’a été appliqué."
        case .readOnly(let reason): reason
        case .unknownCell(let address): "Le projet modifie l’adresse \(address.hex), qui n’appartient à aucune carte connue."
        case .lockedMap(let title): "Le projet modifie « \(title) », une carte en lecture seule."
        case .duplicateCell(let address): "Le projet modifie deux fois l’adresse \(address.hex)."
        case .wrongOldValue(let address): "L’ancienne valeur à l’adresse \(address.hex) ne correspond pas au fichier d’origine."
        case .implausible(let title): "Le projet contient une valeur impossible dans « \(title) »."
        case .unknownParent: "Cette version part d’une version absente du projet."
        case .readingsDiffer: "Les deux lectures ne sont pas identiques. L’une des deux est abîmée : relis le calculateur jusqu’à obtenir deux fichiers égaux."
        case .sameFile: "C’est le fichier déjà ouvert, ou sa copie. Relis le calculateur une seconde fois et choisis ce nouveau fichier."
        case .duplicateRevision: "Deux versions du projet portent le même identifiant."
        }
    }
}

extension Int {
    var hex: String { String(format: "0x%05X", self) }
}

/// A file that left the app, to recognise it when the car is read again.
public struct Shipment: Hashable, Codable, Sendable {
    public let version: String
    public let sha256: String
    public let date: Date
}

/// Work done on one original file. Holds changes only, never the firmware itself.
public struct Project: Identifiable, Hashable, Codable, Sendable {
    public static let currentFormat = 1
    public let format: Int
    public let id: UUID
    public var name: String
    public let created: Date
    public let originalSHA256: String
    public let reference: String?
    public let software: String?
    public private(set) var revisions: [Revision]
    /// When a second, separate reading of the control unit gave the same bytes. The checksums leave 80 KB of program unwatched.
    public private(set) var confirmed: Date?
    /// Modification date of the first file, to refuse its copy as a second reading.
    public private(set) var source: Date?
    public private(set) var shipments: [Shipment]?

    public init(name: String, original: Calibration, created: Date = Date(), source: Date? = nil) {
        format = Self.currentFormat
        id = UUID()
        self.name = name
        self.created = created
        originalSHA256 = original.sha256
        reference = original.identity.reference
        software = original.identity.softwareNumber
        revisions = []
        self.source = source
    }

    /// The sample file needs no second reading: it never leaves the app.
    public func isConfirmed(for original: Calibration) -> Bool { confirmed != nil || original.identity.isDemo }
    public mutating func confirm(_ reading: Data, written: Date?, date: Date = Date()) throws(ProjectError) {
        guard Firmware.hash(reading) == originalSHA256 else { throw .readingsDiffer }
        if let written, let source, abs(written.timeIntervalSince(source)) < 2 { throw .sameFile }
        confirmed = date
    }
    public mutating func ship(_ export: Export, version: String, date: Date = Date()) {
        shipments = (shipments ?? []).filter { $0.sha256 != export.sha256 } + [.init(version: version, sha256: export.sha256, date: date)]
    }
    /// The exported version a reading contains, whatever is on the table now.
    public func shipment(of reading: Data) -> Shipment? {
        let digest = Firmware.hash(reading)
        return shipments?.last { $0.sha256 == digest }
    }

    public func revision(_ id: UUID) -> Revision? { revisions.first { $0.id == id } }
    public func children(of id: UUID?) -> [Revision] { revisions.filter { $0.parent == id } }

    /// Adds a revision after replaying it on the original.
    public mutating func add(_ revision: Revision, on original: Calibration) throws(ProjectError) {
        if self.revision(revision.id) != nil { throw .duplicateRevision }
        if let parent = revision.parent, self.revision(parent) == nil { throw .unknownParent }
        _ = try replay(revision, on: original)
        revisions.append(revision)
    }
    public mutating func rename(_ id: UUID, name: String, note: String) {
        guard let index = revisions.firstIndex(where: { $0.id == id }) else { return }
        revisions[index].name = name
        revisions[index].note = note
    }
    /// Removes a revision. Its children attach to its parent, their content does not change.
    public mutating func remove(_ id: UUID) {
        guard let removed = revision(id) else { return }
        revisions = revisions.filter { $0.id != id }.map {
            $0.parent == id
                ? Revision(id: $0.id, name: $0.name, date: $0.date, note: $0.note, parent: removed.parent, changes: $0.changes) : $0
        }
    }

    /// Checks everything a stored project claims before it can be used.
    public func validate(on original: Calibration) throws(ProjectError) {
        guard format <= Self.currentFormat, format > 0 else { throw .unsupportedFormat(format) }
        guard original.sha256 == originalSHA256 else { throw .wrongOriginal }
        guard Set(revisions.map(\.id)).count == revisions.count else { throw .duplicateRevision }
        // A parent always comes before its children, which also rules out loops.
        var seen: Set<UUID> = []
        for revision in revisions {
            if let parent = revision.parent, !seen.contains(parent) { throw .unknownParent }
            seen.insert(revision.id)
            _ = try replay(revision, on: original)
        }
    }

    /// The original with the changes of a revision. Checksums are left as they were.
    public func replay(_ revision: Revision, on original: Calibration) throws(ProjectError) -> Firmware {
        guard format <= Self.currentFormat, format > 0 else { throw .unsupportedFormat(format) }
        guard original.sha256 == originalSHA256 else { throw .wrongOriginal }
        return try original.applying(revision.changes)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
    public init(encoded data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self = try decoder.decode(Self.self, from: data)
    }
}

extension Calibration {
    /// Applies changes to a copy, refusing any cell that is not provably editable.
    func applying(_ changes: [CellChange]) throws(ProjectError) -> Firmware {
        if let reason = restrictions.first { throw .readOnly(reason) }
        var copy = firmware
        var seen: Set<Int> = []
        for change in changes {
            guard change.address >= 0, let map = map(at: change.address), map.cell(at: change.address) != nil else {
                throw .unknownCell(change.address)
            }
            guard map.lock == nil else { throw .lockedMap(map.title) }
            guard seen.insert(change.address).inserted else { throw .duplicateCell(change.address) }
            guard firmware.signed(change.address) == change.old else { throw .wrongOldValue(change.address) }
            guard map.accepts(change.new) else { throw .implausible(map.title) }
            copy.write(change.new, at: change.address)
        }
        return copy
    }
}

extension CalibrationMap {
    /// Above 32 000 the published tools read a negative number: never write there.
    func accepts(_ raw: Int16) -> Bool {
        let step = abs(scale.factor) / 2
        let value = scale.physical(raw)
        return raw <= 32_000 && value >= kind.plausible.lowerBound - step && value <= kind.plausible.upperBound + step
    }
}
