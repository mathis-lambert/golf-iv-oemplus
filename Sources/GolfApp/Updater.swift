import Foundation
import Observation
import Sparkle

/// Updates from the public feed of the releases, signed by the release workflow. Sparkle does the work and shows its windows.
/// It stays still while the app talks to the car: an update must never close a dialogue with a control unit.
@MainActor @Observable
final class Updater: NSObject, SPUUpdaterDelegate {
    private static let betaKey = "updatesIncludeBetas"
    private(set) var ready = false
    var betas: Bool { didSet { UserDefaults.standard.set(betas, forKey: Self.betaKey); controller?.updater.resetUpdateCycle() } }
    var automatic = false { didSet { if automatic != oldValue { controller?.updater.automaticallyChecksForUpdates = automatic } } }
    @ObservationIgnored private var idle: @MainActor () -> Bool = { true }
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    override init() {
        // Someone who installed a beta keeps receiving them, until they say otherwise.
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        betas = UserDefaults.standard.object(forKey: Self.betaKey) as? Bool ?? version.contains("-beta.")
        super.init()
    }

    /// Only the published builds have a build number. The others never look for updates.
    func start(idle: @escaping @MainActor () -> Bool) {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        guard controller == nil, build != "0" else { return }
        self.idle = idle
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        observations = [
            controller.updater.observe(\.canCheckForUpdates, options: .initial) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            },
            controller.updater.observe(\.automaticallyChecksForUpdates, options: .initial) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            },
        ]
    }

    func check() { controller?.checkForUpdates(nil) }

    private func refresh() {
        guard let updater = controller?.updater else { return }
        ready = updater.canCheckForUpdates
        automatic = updater.automaticallyChecksForUpdates
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> { betas ? ["beta"] : [] }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard !idle() else { return }
        // Sparkle counts a refused check as done and waits for a day: look again as soon as the car is free.
        if updateCheck == .updatesInBackground { whenIdle { updater.checkForUpdatesInBackground() } }
        throw NSError(
            domain: "GolfIV.Updater", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Une opération est en cours avec la voiture. Réessaie quand elle est finie."])
    }

    func updater(
        _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        if idle() { return false }
        whenIdle(installHandler)
        return true
    }

    private func whenIdle(_ action: @escaping () -> Void) {
        Task {
            while !idle() { try? await Task.sleep(for: .seconds(1)) }
            action()
        }
    }
}
