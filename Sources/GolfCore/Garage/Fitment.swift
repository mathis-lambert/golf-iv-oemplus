import Foundation

public struct TyreSize: Equatable, Sendable {
    public let width: Int
    public let ratio: Int
    public let rim: Int
    public var label: String { "\(width)/\(ratio) R\(rim)" }
    public var sidewall: Double { Double(width * ratio) / 100 }
    public var diameter: Double { 25.4 * Double(rim) + 2 * sidewall }
}

extension Configuration.Rims {
    public var tag: String {
        switch self {
        case .star: "Star"
        case .six: "Six"
        case .mesh: "Mesh"
        case .aristo: "Aristo"
        }
    }

    public var name: String {
        switch self {
        case .star: "Avus II"
        case .six: "Montréal II"
        case .mesh: "VZ"
        case .aristo: "Aristo"
        }
    }

    public var width: Double {
        switch self {
        case .star: 6
        case .six: 6.5
        case .mesh, .aristo: 7.5
        }
    }

    public var et: Int { self == .six ? 42 : 38 }

    public func tyre(alternate: Bool) -> TyreSize {
        switch self {
        case .star: .init(width: alternate ? 205 : 195, ratio: alternate ? 60 : 65, rim: 15)
        case .six: .init(width: alternate ? 215 : 205, ratio: 55, rim: 16)
        case .mesh: .init(width: alternate ? 215 : 225, ratio: 45, rim: 17)
        case .aristo: .init(width: alternate ? 215 : 225, ratio: 40, rim: 18)
        }
    }
}

/// Visual fitment in millimetres. Axle track and wheel lip are independent of tyre width.
public struct Fitment: Equatable, Codable, Sendable {
    public var alternate = false
    public var front = 0
    public var rear = 0
    public var et: Int?
    public init() {}

    public var isValid: Bool {
        (0...25).contains(front) && (0...25).contains(rear) && (20...55).contains(et ?? 38)
    }

    public func effectiveET(_ rim: Configuration.Rims, frontAxle: Bool) -> Int {
        (et ?? rim.et) - (frontAxle ? front : rear)
    }

    /// The different nominal ETs are already modelled in the USDZ.
    public func shift(_ rim: Configuration.Rims, frontAxle: Bool) -> Int {
        rim.et - effectiveET(rim, frontAxle: frontAxle)
    }

    public func outerLip(_ rim: Configuration.Rims, frontAxle: Bool) -> Double {
        let reference = Configuration.Rims.star
        return (rim.width - reference.width) * 12.7 + Double(reference.et - effectiveET(rim, frontAxle: frontAxle))
    }
}

/// Artist opacity, not a measured visible light transmission (VLT).
public struct Glazing: Equatable, Codable, Sendable {
    public var front = 16
    public var rear = 28
    public var hatch = 28

    public init() {}

    public var isValid: Bool { [front, rear, hatch].allSatisfy { (5...95).contains($0) } }
}

extension Configuration {
    public var fitment: Fitment {
        get { mounting ?? Fitment() }
        set { mounting = newValue == Fitment() ? nil : newValue }
    }
    public var tyre: TyreSize { rims.tyre(alternate: fitment.alternate) }
    public var glazing: Glazing {
        get { shades ?? Glazing() }
        set { shades = newValue == Glazing() ? nil : newValue }
    }
}
