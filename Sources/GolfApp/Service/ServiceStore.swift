import GolfCore
import SwiftUI

/// Shared by the home screen and the service book. A malformed file stays intact.
@Observable @MainActor
final class ServiceStore {
    private(set) var log = ServiceLog()
    private(set) var unreadable = false
    private(set) var busy = false
    var focus: UUID?
    var nextReminder: ServiceReminder? { log.reminders.first }
    let files: ServiceFiles

    init(directory: URL) {
        files = ServiceFiles(directory: directory)
        reload()
    }

    func reload() {
        do {
            log = try files.load()
            unreadable = false
        } catch {
            log = ServiceLog()
            unreadable = true
        }
    }

    func save(_ proposed: ServiceLog, adding urls: [URL] = [], to id: UUID? = nil) async throws {
        guard !unreadable else { throw ServiceError.invalid("Carnet illisible, saisie suspendue.") }
        let previous = log
        log = try await perform { files in
            try files.save(proposed, against: previous, adding: urls, to: id)
        }
    }

    func restore(from source: URL, preview: ServiceLog) async throws {
        log = try await perform { files in try files.restore(from: source, preview: preview) }
        unreadable = false
        focus = nil
    }

    func perform<T: Sendable>(_ action: @Sendable @escaping (ServiceFiles) throws -> T) async throws -> T {
        guard !busy else { throw ServiceError.invalid("Une opération est déjà en cours.") }
        busy = true
        defer { busy = false }
        let storage = files
        return try await Task.detached(priority: .userInitiated) { try action(storage) }.value
    }
}
