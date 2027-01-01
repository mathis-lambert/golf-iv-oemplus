import GolfCore
import SwiftUI
import UniformTypeIdentifiers

@Observable @MainActor
final class DriveStore {
    let archive: DriveArchive
    private(set) var headers = [DriveHeader]()
    private(set) var current: DriveRun?
    private(set) var selected: DriveRun?
    private(set) var loading = false
    private(set) var stopping = false
    var error: String?
    var signal = DriveSignal.rpm
    /// Everything the engine offers among the generic measurements.
    let requested = Set(DriveSignal.allCases.filter { $0.pid != nil })
    var recording: Bool { current != nil }
    var busy: Bool { recording || loading || stopping }
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var journal: DriveJournal?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private(set) var failed = false
    private(set) var skipped = 0
    /// Asked once, a damaged file is not read again and again.
    @ObservationIgnored private var unreadable: UUID?
    @ObservationIgnored private var generation = UUID()

    init(directory: URL) {
        archive = DriveArchive(directory: directory)
        reload()
    }

    func reload() {
        guard !recording else { return }
        generation = UUID()
        let id = generation
        loading = true
        selected = nil
        Task {
            defer { if id == generation { loading = false } }
            do {
                let list = try await Task.detached { [archive] in try archive.index() }.value
                if id == generation { headers = list.headers; skipped = list.skipped }
            } catch { if id == generation { self.error = error.localizedDescription } }
        }
    }

    func select(_ header: DriveHeader) {
        guard !busy, unreadable != header.id else { return }
        loading = true
        let file = archive.url(header.id)
        let id = generation
        Task {
            defer { if generation == id { loading = false } }
            do {
                let run = try await Task.detached { try DriveArchive.read(file: file) }.value
                guard id == generation else { return }
                selected = run
            } catch { unreadable = header.id; self.error = error.localizedDescription }
        }
    }

    func start(simulation: String?, link: (any CarLink)?) {
        guard !busy, simulation != nil || (link != nil && !requested.isEmpty) else { return }
        let header = DriveHeader(simulation: simulation)
        error = nil
        selected = nil
        failed = false
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Relevé de roulage")
        current = DriveRun(header: header)
        if simulation == nil, let link {
            worker = Task.detached(priority: .userInitiated) { [requested, weak self] in
                do {
                    defer { Task { await link.close() } }
                    try await link.record(requested) { [weak self] point in
                        try await self?.receive(point, id: header.id)
                    }
                    await self?.finish(id: header.id)
                } catch is CancellationError {
                    await self?.finish(id: header.id)
                } catch {
                    await self?.finish(id: header.id, failure: error.localizedDescription)
                }
            }
        }
    }

    func append(_ sample: Sample) {
        guard !stopping, let header = current?.header, header.simulation != nil else { return }
        let second = (current?.samples.last?.second ?? -1) + 1
        do {
            try receive(DriveSample(second: second, simulated: sample), id: header.id)
        } catch { finish(id: header.id, failure: error.localizedDescription) }
    }

    private func receive(_ point: DriveSample, id: UUID) throws {
        guard let header = current?.header, header.id == id, !stopping else { throw CancellationError() }
        if journal == nil {
            // Anchor USB time at the first returned packet, after the slow wake-up.
            let origin = header.simulation == nil
                ? DriveHeader(simulation: nil, id: header.id, start: Date().addingTimeInterval(-Double(point.second)))
                : header
            current = DriveRun(header: origin)
            journal = DriveJournal(archive: archive, header: origin)
        }
        try append(.sample(point))
        if point[signal] == nil { signal = point.signals.first ?? .rpm }
    }

    private func append(_ event: DriveEvent) throws {
        guard let journal, !failed else { throw DriveError.write }
        do {
            try current?.append(event)
            try journal.send(event)
        } catch {
            failed = true
            throw error
        }
    }

    func mark(_ title: String = "") {
        guard let point = current?.samples.last, current?.marks[point.second] == nil, !stopping else { return }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = text.isEmpty ? "Repère \((current?.marks.count ?? 0) + 1)" : String(text.prefix(100))
        do { try append(.marker(point.second, label)) }
        catch { self.error = error.localizedDescription; stop() }
    }

    func stop() {
        guard !stopping, let id = current?.header.id else { return }
        if let worker {
            stopping = true
            worker.cancel()
        } else { finish(id: id) }
    }

    private func finish(id: UUID, failure: String? = nil) {
        guard current?.header.id == id else { return }
        if let failure { error = failure }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        worker = nil
        stopping = true
        let completed = failure == nil && !failed
        Task {
            do {
                if let journal {
                    if completed {
                        do { try journal.send(.end) }
                        catch {
                            failed = true
                            self.error = error.localizedDescription
                        }
                    }
                    try await journal.close()
                    if completed && !failed { try current?.append(.end) }
                }
            } catch {
                failed = true
                self.error = error.localizedDescription
            }
            let run = current
            journal = nil
            current = nil
            stopping = false
            if failed {
                reload()
            } else if let run, !run.samples.isEmpty {
                headers.insert(run.header, at: 0)
                selected = run
            }
        }
    }

    func discard(_ id: UUID) {
        guard !busy else { return }
        do {
            try FileManager.default.trashItem(at: archive.url(id), resultingItemURL: nil)
            selected = nil
            headers.removeAll { $0.id == id }
        } catch { self.error = error.localizedDescription }
    }

    func export(_ run: DriveRun, csv: Bool) {
        guard !busy else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Roulage-" + String(run.header.id.uuidString.prefix(8)) + (csv ? ".csv" : ".jsonl")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let source = archive.url(run.header.id)
        guard url.standardizedFileURL != source.standardizedFileURL else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                try await Task.detached {
                    let data = csv ? Data(run.csv.utf8) : try Data(contentsOf: source)
                    try data.write(to: url, options: .atomic)
                }.value
            } catch { self.error = error.localizedDescription }
        }
    }

    func restore() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "jsonl") ?? .data]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                let run = try await Task.detached { [archive] in try archive.saveImported(url) }.value
                selected = run
                headers.append(run.header)
                headers.sort { $0.start > $1.start }
            } catch { self.error = error.localizedDescription }
        }
    }
}
