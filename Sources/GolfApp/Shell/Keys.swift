import AppKit

/// Menus answer to the arrow keys, like those of a console game.
@MainActor final class Keys {
    private var monitor: Any?
    func listen(_ w: Workshop) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak w] event in
            let code = event.keyCode, plain = event.modifierFlags.isDisjoint(with: [.command, .option, .control])
            let free = event.window?.attachedSheet == nil && !(event.window is NSPanel) && !(event.window?.firstResponder is NSText)
            guard plain, free else { return event }
            return MainActor.assumeIsolated { w.map { Self.press(code, $0) } ?? false } ? nil : event
        }
    }
    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private static func press(_ code: UInt16, _ w: Workshop) -> Bool {
        guard !w.welcome, !w.finding, !w.restoring, w.error == nil, w.stage.loading == .ready else { return false }
        let items = (w.path.isEmpty ? w.preferences.home : w.place?.menu ?? []).map(\.place)
        guard !items.isEmpty else { return false }
        let rank = w.pointed.flatMap(items.firstIndex)
        switch code {
        case 125: w.pointed = items[((rank ?? -1) + 1) % items.count]
        case 126: w.pointed = items[((rank ?? items.count) - 1 + items.count) % items.count]
        case 36, 76, 124: guard let place = w.pointed else { return false }; w.open(place)
        case 123: guard !w.path.isEmpty else { return false }; w.back()
        default: return false
        }
        return true
    }
}
