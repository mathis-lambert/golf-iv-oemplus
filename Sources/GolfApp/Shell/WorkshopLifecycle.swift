import AppKit

/// AppKit must not unload USD libraries during an import or interrupt a journal flush.
@MainActor final class WorkshopLifecycle: NSObject, NSApplicationDelegate {
    weak var session: Workshop?
    var reopen: (() -> Void)?
    private var quitting = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        prepareTermination { sender.reply(toApplicationShouldTerminate: $0) }
    }

    func applicationWillTerminate(_ notification: Notification) { session?.desk.close() }

    func prepareTermination(reply: @escaping (Bool) -> Void) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        session?.flush()
        if let session, session.restoring || session.service.busy || session.busy || session.drive.loading {
            session.error = "Une opération est en cours. Attends sa fin avant de quitter."
            reopen?()
            return .terminateCancel
        }
        let source = ModelSource.shared
        let flushing = session?.drive.recording == true
        let linked = session?.unit != nil || session?.checking == true
        guard source.importing || flushing || linked else { return .terminateNow }
        quitting = true
        session?.drive.stop()
        Task {
            await source.waitForImport()
            await session?.hangUp()
            while session?.drive.busy == true {
                try? await Task.sleep(for: .milliseconds(50))
            }
            let failed = flushing && session?.drive.failed == true
            quitting = false
            reply(!failed)
            if failed {
                reopen?()
                session?.error =
                    "Le trajet n’a pas pu être finalisé. Vérifie l’historique avant de quitter à nouveau."
            }
        }
        return .terminateLater
    }
}
