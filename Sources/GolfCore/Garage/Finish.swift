public struct Finish: Identifiable, Sendable {
    public enum Surface: String, Sendable, CaseIterable {
        case solid = "Unie"
        case metal = "Métallisée"
        case pearl = "Nacrée"
        public var metalness: Double {
            switch self {
            case .solid: 0
            case .metal: 0.92
            case .pearl: 0.72
            }
        }
        /// Strength of the flakes in the colour coat.
        public var flakes: Double {
            switch self {
            case .solid: 0
            case .metal: 0.34
            case .pearl: 0.24
            }
        }
    }
    public let id: String
    public let sales: String
    public let name: String
    public let surface: Surface
    /// Art-directed sRGB preview, never a mixing formula.
    public let rgb: Int
    /// Same preview seen at a grazing angle. Solid colours only deepen under the clear coat.
    public let flop: Int
    public let source: String
    public var inUKBrochure: Bool { source == Self.brochure }
    static let brochure = "VW UK · 2003"
    init(
        _ code: String, _ sales: String, _ name: String, _ surface: Surface, _ rgb: Int,
        flop: Int? = nil, _ source: String = Finish.brochure
    ) {
        id = code
        self.sales = sales
        self.name = name
        self.surface = surface
        self.rgb = rgb
        self.flop = flop ?? [16, 8, 0].reduce(0) { $0 | ((((rgb >> $1) & 255) * 4 / 5) << $1) }
        self.source = source
    }
    public static let range: [Finish] = [
        .init("L041", "A1", "Noir", .solid, 0x0E0F11),
        .init("LB9A", "B4", "Blanc Candy", .solid, 0xE6E5DD),
        .init("LA5G", "D3", "Bleu encre", .solid, 0x15233F),
        .init("LY3D", "G2", "Rouge Tornado", .solid, 0xAE070D),
        .init("LP3G", "D8", "Rouge Flash", .solid, 0xD41A10, "DE · 1998–99"),
        .init("LD1B", "9108", "Jaune", .solid, 0xFBC412, "DE · 2000–02"),
        .init("LA7W", "8E", "Argent Reflex", .metal, 0xC3C7CB, flop: 0x868C93),
        .init("LA1W", "1W", "Beige désert", .metal, 0xBFAE96, flop: 0x857660),
        .init("LA6P", "L3", "Vert Cosmic", .metal, 0x97AC6A, flop: 0x5A7040, "DE · 1998–99"),
        .init("LB7Z", "X1", "Argent Satin", .metal, 0xAEB4B9, flop: 0x747B83, "DE · 1998–99"),
        .init("LB5N", "7D", "Bleu Indigo", .pearl, 0x1F3A66, flop: 0x141A45),
        .init("LC7V", "F8", "Gris anthracite", .pearl, 0x515C67, flop: 0x2B333F),
        .init("LC6M", "T3", "Vert Bright", .pearl, 0x0E7A55, flop: 0x064A4A),
        .init("LC9Z", "Z4", "Noir Magic", .pearl, 0x1A1D24, flop: 0x12142A),
        .init("LW5Z", "1D", "Bleu Jazz", .pearl, 0x0F5CB8, flop: 0x1B2F96),
        .init("LC6W", "6F", "Vert Collection", .pearl, 0x1F4C3A, flop: 0x0E2C30),
        .init("LC3X", "9W", "Rouge Murano", .pearl, 0x7A1C30, flop: 0x43103A),
        .init("LC6X", "8Z", "Vert Océan", .pearl, 0x2E7072, flop: 0x1B4470),
        .init("LC5H", "J1", "Bleu Atlantique", .pearl, 0x3F6086, flop: 0x2B3A74, "DE · 1998–99"),
        .init("LC3K", "G9", "Rouge Canyon", .pearl, 0x9A2F2A, flop: 0x5F1830, "DE · 1998–99"),
        .init("LB5R", "9955", "Bleu profond", .pearl, 0x0F3C9E, flop: 0x1A1F7C, "Golf IV R32"),
    ]
}
