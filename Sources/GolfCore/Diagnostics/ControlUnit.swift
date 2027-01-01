import Foundation

public enum Capability: String, Codable, Sendable, CaseIterable {
    case faults, groups, actuators, basic, adaptation, coding, login
}

/// What a control unit says about itself when a session opens.
public struct UnitInfo: Equatable, Sendable {
    public let module: Module
    public let transport: String
    public let identity: String
    public let coding: Int?
    public let workshop: Int?
    public let capabilities: Set<Capability>

    public init(
        module: Module, transport: String, identity: String, coding: Int?, workshop: Int?,
        capabilities: Set<Capability>
    ) {
        self.module = module
        self.transport = transport
        self.identity = identity
        self.coding = coding
        self.workshop = workshop
        self.capabilities = capabilities
    }
    /// First word of the identity, the Volkswagen part number.
    public var part: String { String(identity.split(separator: " ").prefix(3).joined(separator: " ").prefix(16)) }
}

/// One open session. Calls block, so they stay inside the actor that owns the line.
public protocol ControlUnit: AnyObject {
    var identity: String { get }
    var coding: Int? { get }
    var workshop: Int? { get }
    var trace: [String] { get }
    var capabilities: Set<Capability> { get }
    func faults() throws -> [Fault]
    /// Erases the memory, then reads it again. What is still wrong comes back.
    func clearFaults() throws -> [Fault]
    func group(_ number: UInt8) throws -> [Measurement]
    /// Runs a basic setting and shows its fields. It goes on while the same group is asked again.
    func basic(_ group: UInt8) throws -> [Measurement]
    /// Stops the basic setting or the output test that is running. False when only the end of the session stops it.
    func stop() -> Bool
    /// Last chance to stop what runs, after an exchange went wrong.
    func giveUp()
    /// Starts the next output test. Nil once the control unit has run them all.
    func actuate() throws -> Int?
    func login(_ code: Int) throws
    func adaptation(_ channel: UInt8) throws -> Int
    func testAdaptation(_ channel: UInt8, _ value: Int) throws -> Int
    func saveAdaptation(_ channel: UInt8, _ value: Int) throws -> Int
    func write(coding: Int) throws
    /// Keeps the session open while nothing else is asked.
    func pulse() throws
    func close()
}

extension ControlUnit {
    public func basic(_ group: UInt8) throws -> [Measurement] { throw LinkError.unsupported }
    public func stop() -> Bool { true }
    public func giveUp() {}
    public func actuate() throws -> Int? { throw LinkError.unsupported }
    public func login(_ code: Int) throws { throw LinkError.unsupported }
    public func adaptation(_ channel: UInt8) throws -> Int { throw LinkError.unsupported }
    public func testAdaptation(_ channel: UInt8, _ value: Int) throws -> Int { throw LinkError.unsupported }
    public func saveAdaptation(_ channel: UInt8, _ value: Int) throws -> Int { throw LinkError.unsupported }
    public func write(coding: Int) throws { throw LinkError.unsupported }

    public func info(_ module: Module, transport: String) -> UnitInfo {
        UnitInfo(
            module: module, transport: transport, identity: identity, coding: coding, workshop: workshop,
            capabilities: capabilities.intersection(module.allowed))
    }
}

/// Owner of the line, a real cable or the demonstration car.
public protocol DiagnosticLink: Actor {
    func open(_ module: Module) async throws -> UnitInfo
    func run<T: Sendable>(_ job: @Sendable (any ControlUnit) throws -> T) async throws -> T
    func close() async
}

extension Module {
    /// What the app agrees to ask, whatever the control unit supports.
    /// Brakes and immobiliser keep their settings. Airbags are never contacted.
    public var allowed: Set<Capability> {
        switch self {
        case .airbags: []
        case .immobilizer: [.faults, .groups]
        case .abs: [.faults, .groups]
        case .cluster: [.faults, .groups, .actuators, .adaptation, .coding]
        default: Set(Capability.allCases)
        }
    }

    /// Odometer, key and remote learning and the erasing of learned values are out of reach.
    public func protects(channel: Int) -> Bool {
        switch self {
        case .cluster: [0, 9, 21, 22, 23, 50].contains(channel)
        // 0 clears the remote controls, 1 learns new ones.
        case .comfort, .locking: [0, 1].contains(channel)
        case .abs, .airbags, .immobilizer: true
        // 18 cannot be undone on the pump diesels.
        case .engine: [0, 18].contains(channel)
        default: channel == 0
        }
    }
}
