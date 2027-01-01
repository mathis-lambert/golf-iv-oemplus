import Foundation
import IOKit
import IOKit.serial
import IOKit.usb

/// Serial ports of FTDI cables, FT232R and FT230X.
public enum Ports {
    private static let products = [0x6001, 0x6015]

    /// Ports of KKL cables.
    public static func available() -> [String] { list(cables: true) }
    /// Every other port that may carry an ELM327: another USB chip, or a paired Bluetooth adapter.
    public static func others() -> [String] {
        list(cables: false).filter { !["Bluetooth-Incoming-Port", "debug-console", "wlan-debug"].contains(String($0.dropFirst("/dev/cu.".count))) }
    }

    private static func list(cables: Bool) -> [String] {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var ports: [String] = []
        while case let node = IOIteratorNext(iterator), node != 0 {
            defer { IOObjectRelease(node) }
            func property(_ key: String) -> Any? {
                IORegistryEntrySearchCFProperty(
                    node, kIOServicePlane, key as CFString, nil,
                    IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
            }
            guard let path = property(kIOCalloutDeviceKey) as? String, path.hasPrefix("/dev/cu.") else { continue }
            let kkl = property("idVendor") as? Int == 0x0403 && (property("idProduct") as? Int).map(products.contains) == true
            if kkl || !cables { ports.append(path) }
        }
        return ports.sorted()
    }

    /// The current list, then a new one each time a serial port appears or goes away.
    public static func changes() -> AsyncStream<[String]> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let watcher = Watcher { continuation.yield(available()) }
            continuation.yield(available())
            continuation.onTermination = { _ in watcher.stop() }
        }
    }

    /// Immutable after init, and IOKit calls back on one serial queue.
    private final class Watcher: @unchecked Sendable {
        private let changed: @Sendable () -> Void
        private let queue = DispatchQueue(label: "fr.golfiv.ports")
        private let center = IONotificationPortCreate(kIOMainPortDefault)
        private var iterators = [io_iterator_t]()

        init(changed: @escaping @Sendable () -> Void) {
            self.changed = changed
            IONotificationPortSetDispatchQueue(center, queue)
            let context = Unmanaged.passUnretained(self).toOpaque()
            for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                IOServiceAddMatchingNotification(
                    center, event, IOServiceMatching(kIOSerialBSDServiceValue),
                    { context, iterator in
                        Watcher.drain(iterator)
                        Unmanaged<Watcher>.fromOpaque(context!).takeUnretainedValue().changed()
                    }, context, &iterator)
                // Reading the iterator to its end arms the notification.
                Self.drain(iterator)
                iterators.append(iterator)
            }
        }

        private static func drain(_ iterator: io_iterator_t) {
            while case let node = IOIteratorNext(iterator), node != 0 { IOObjectRelease(node) }
        }

        func stop() {
            queue.sync {
                iterators.forEach { IOObjectRelease($0) }
                IONotificationPortDestroy(center)
            }
        }
    }
}
