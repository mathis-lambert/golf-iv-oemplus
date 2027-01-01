import Foundation
import GolfCore
import Tuning

/// Work left on the table: what was changed since the last version.
struct MapTable: Codable, Sendable {
    var turbo = Turbocharger.unknown
    var base: UUID?
    var changes = [CellChange]()
}

/// One project, open.
struct MapBench: Sendable {
    let project: UUID
    let original: Calibration
    var draft: Draft
    var turbo: Turbocharger
    /// Version the draft starts from.
    var base: UUID?
    var block: Int
    var safety: SafetyReport
    var stock, power: PowerEstimate?
    /// False while the checks are still running on the last change.
    var judged = false

    init(project: UUID, draft: Draft, turbo: Turbocharger = .unknown, base: UUID? = nil) {
        self.project = project
        original = draft.original
        self.draft = draft
        self.turbo = turbo
        self.base = base
        block = original.blocks.first { [original] in $0.isUsed && !original.maps(in: $0.id).isEmpty }?.id ?? 1
        safety = Safety.check(draft, turbo: turbo)
    }
}

/// Engine maps of one car. The file read from the control unit is stored once, under its digest, and never written again.
@Observable @MainActor
final class MapStore {
    nonisolated static let tableSuffix = ".table.json"
    private(set) var projects = [Project]()
    private(set) var bench: MapBench?
    private(set) var opening: UUID?
    private(set) var failure: String?
    var error: String?
    /// Cells to select when the next map opens.
    @ObservationIgnored var focus = [MapCell]()
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var judge: Task<Void, Never>?

    init(car: URL) {
        folder = car.appending(path: WorkshopArchive.maps, directoryHint: .isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        projects = files.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(Self.tableSuffix) }
            .compactMap { try? Project(encoded: Data(contentsOf: $0)) }.sorted { $0.created > $1.created }
    }

    private func file(_ project: UUID) -> URL { folder.appending(path: project.uuidString + ".json") }
    private func table(_ project: UUID) -> URL { folder.appending(path: project.uuidString + Self.tableSuffix) }
    private func original(_ digest: String) -> URL { folder.appending(path: digest + ".bin") }

    // MARK: Projects

    /// Reads a file and starts a project on it. Returns the project to open.
    func start(_ data: Data, name: String, written: Date? = nil) async -> UUID? {
        do {
            let calibration = try await Task.detached { try Calibration(data) }.value
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let place = original(calibration.sha256)
            // A copy damaged on the disk is replaced by the good file.
            if (try? Data(contentsOf: place, options: .uncached)) != data {
                try data.write(to: place, options: .atomic)
                guard try Data(contentsOf: place, options: .uncached) == data else { throw CocoaError(.fileWriteUnknown) }
            }
            let project = Project(name: name, original: calibration, source: written)
            try project.encoded().write(to: file(project.id), options: .atomic)
            projects.insert(project, at: 0)
            set(MapBench(project: project.id, draft: Draft(calibration)))
            return project.id
        } catch { self.error = error.localizedDescription; return nil }
    }

    func open(_ id: UUID) async {
        if bench?.project == id { opening = nil; failure = nil; return }
        guard opening != id, let project = projects.first(where: { $0.id == id }) else { return }
        opening = id
        failure = nil
        let source = original(project.originalSHA256), table = table(id)
        do {
            let next = try await Task.detached {
                let calibration = try Calibration(try Data(contentsOf: source))
                try project.validate(on: calibration)
                var left = MapTable(), lost = false
                if FileManager.default.fileExists(atPath: table.path) {
                    do { left = try JSONDecoder().decode(MapTable.self, from: Data(contentsOf: table)) } catch {
                        // Kept aside, for the owner to look at.
                        lost = true
                        try FileManager.default.moveItem(at: table, to: table.appendingPathExtension("illisible-" + UUID().uuidString.prefix(8)))
                    }
                }
                let draft = try Draft(calibration, revision: Revision(name: "", changes: left.changes), of: project)
                return (MapBench(project: id, draft: draft, turbo: left.turbo, base: left.base.flatMap { project.revision($0)?.id }), lost)
            }.value
            guard opening == id else { return }
            set(next.0)
            if next.1 { error = "Le travail en cours de ce projet est illisible. L’app l’a gardé à côté et repart de l’origine. Tes versions enregistrées sont intactes." }
        } catch { if opening == id { failure = "Ce projet ne s’ouvre pas. " + error.localizedDescription } }
        if opening == id { opening = nil }
    }
    private func set(_ next: MapBench) {
        bench = next
        opening = nil
        check()
    }
    func rename(_ id: UUID, _ name: String) {
        change(id) { $0.name = name }
    }
    @discardableResult private func change(_ id: UUID, _ work: (inout Project) throws -> Void) -> Bool {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return false }
        var next = projects[index]
        do {
            try work(&next)
            try next.encoded().write(to: file(id), options: .atomic)
            projects[index] = next
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    /// The files go to the bin of the Mac. An original shared with another project stays.
    func remove(_ project: Project) {
        do {
            var files = [file(project.id), table(project.id)]
            if !projects.contains(where: { $0.id != project.id && $0.originalSHA256 == project.originalSHA256 }) { files.append(original(project.originalSHA256)) }
            for url in files where FileManager.default.fileExists(atPath: url.path) { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            projects.removeAll { $0.id == project.id }
            if bench?.project == project.id { bench = nil }
        } catch { self.error = error.localizedDescription }
    }

    // MARK: Editing

    var project: Project? { bench.flatMap { bench in projects.first { $0.id == bench.project } } }
    /// Something changed since the version the draft starts from.
    var unsaved: Bool {
        guard let bench else { return false }
        return Set(bench.draft.changes) != Set(bench.base.flatMap { project?.revision($0)?.changes } ?? [])
    }
    func edit(_ work: (inout Draft) throws -> Void) {
        guard var next = bench else { return }
        do { try work(&next.draft) } catch { self.error = error.localizedDescription; return }
        bench = next
        keep()
        check()
    }
    func turbo(_ value: Turbocharger) {
        bench?.turbo = value
        keep()
        check()
    }
    func block(_ value: Int) {
        bench?.block = value
        check()
    }
    private func keep() {
        guard let bench else { return }
        do { try JSONEncoder().encode(MapTable(turbo: bench.turbo, base: bench.base, changes: bench.draft.changes)).write(to: table(bench.project), options: .atomic) } catch { self.error = error.localizedDescription }
    }
    /// Safety and estimate follow each change, away from the interface.
    private func check() {
        judge?.cancel()
        bench?.judged = false
        guard let bench else { return }
        judge = Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let found = await Task.detached {
                (Safety.check(bench.draft, turbo: bench.turbo), PowerEstimate(bench.original, block: bench.block), PowerEstimate(bench.original, firmware: bench.draft.firmware, block: bench.block))
            }.value
            guard !Task.isCancelled, self.bench?.project == bench.project else { return }
            self.bench?.safety = found.0
            self.bench?.stock = found.1
            self.bench?.power = found.2
            self.bench?.judged = true
        }
    }

    // MARK: Versions

    @discardableResult func save(_ name: String, note: String) -> Bool {
        guard let bench else { return false }
        let revision = bench.draft.revision(name: name, note: note, parent: bench.base)
        guard change(bench.project, { try $0.add(revision, on: bench.original) }) else { return false }
        self.bench?.base = revision.id
        keep()
        return true
    }
    /// Puts a version back on the table, or the original.
    func take(_ revision: Revision?) {
        guard let bench, let project else { return }
        do {
            self.bench?.draft = try revision.map { try Draft(bench.original, revision: $0, of: project) } ?? Draft(bench.original)
            self.bench?.base = revision?.id
            keep()
            check()
        } catch { self.error = error.localizedDescription }
    }
    func remove(_ revision: Revision) {
        guard let bench, change(bench.project, { $0.remove(revision.id) }) else { return }
        if bench.base == revision.id { self.bench?.base = nil; keep() }
    }

    /// A second reading of the control unit, byte for byte the same.
    func confirm(_ reading: Data, written: Date?) -> Bool {
        guard let bench else { return false }
        return change(bench.project) { try $0.confirm(reading, written: written) }
    }
    func shipped(_ export: Export) {
        guard let bench else { return }
        let name = bench.base.flatMap { project?.revision($0)?.name } ?? ""
        change(bench.project) { $0.ship(export, version: name) }
    }

    // MARK: Export

    /// The checked file of the version on the table.
    func export(accepting warnings: Bool) async throws -> Export {
        guard let bench, let project, !unsaved, let revision = bench.base.flatMap(project.revision) else { throw CocoaError(.fileNoSuchFile) }
        return try await Task.detached { try Export(revision, of: project, on: bench.original, turbo: bench.turbo, acceptWarnings: warnings) }.value
    }
}
