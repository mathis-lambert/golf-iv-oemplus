import Foundation

/// Converts a stored word into a physical value.
public struct MapScale: Hashable, Sendable {
    public let title: String
    public let unit: String
    public let factor: Double
    public let offset: Double
    public let digits: Int

    init(_ title: String, _ unit: String, _ factor: Double, _ offset: Double = 0, digits: Int = 0) {
        self.title = title
        self.unit = unit
        self.factor = factor
        self.offset = offset
        self.digits = digits
    }

    public func physical(_ raw: Int16) -> Double { Double(raw) * factor + offset }
    /// Nearest stored word, nil when it does not fit a signed word.
    public func raw(_ value: Double) -> Int16? {
        let word = ((value - offset) / factor).rounded()
        return word.isFinite ? Int16(exactly: word) : nil
    }
    public func text(_ value: Double) -> String {
        let value = abs(value) < 0.5 * pow(10, -Double(digits)) ? 0 : value
        let number = value.formatted(.number.precision(.fractionLength(digits)).locale(Self.french))
        return unit.isEmpty ? number : "\(number) \(unit)"
    }
    static let french = Locale(identifier: "fr_FR")

    static let speed = MapScale("Régime", "tr/min", 1)
    static let fuel = MapScale("Quantité injectée", "mg/cp", 0.01, digits: 1)
    static let air = MapScale("Masse d’air", "mg/cp", 0.1)
    static let pressure = MapScale("Pression absolue", "mbar", 1)
    static let atmosphere = MapScale("Pression atmosphérique", "mbar", 1)
    static let pedal = MapScale("Pédale", "%", 0.01)
    static let temperature = MapScale("Température", "°C", 0.1, -273.1)
    static let advance = MapScale("Avance à l’injection", "° avant PMH", -0.023437, 78, digits: 1)
    static let duration = MapScale("Durée d’injection", "° vilebrequin", 0.023437, digits: 1)
    static let duty = MapScale("Commande du turbo", "%", -0.01, 100)
    static let raw = MapScale("Valeur brute", "", 1)
}
