import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct ServiceAttachment: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let bytes: Int
    public let sha256: String
    public let format: Format

    public enum Format: String, Sendable, Codable {
        case pdf, jpg, png, heic

        fileprivate static func identify(_ data: Data) throws -> Format {
            if data.starts(with: "%PDF-".utf8), let provider = CGDataProvider(data: data as CFData),
                let document = CGPDFDocument(provider), document.isUnlocked, document.numberOfPages > 0
            {
                return .pdf
            }
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
                CGImageSourceGetCount(source) > 0,
                let type = CGImageSourceGetType(source) as String?
            {
                let format: Format
                switch type {
                case UTType.jpeg.identifier: format = .jpg
                case UTType.png.identifier: format = .png
                case UTType.heic.identifier: format = .heic
                default: throw ServiceError.invalid("Choisis une image JPEG, PNG ou HEIC.")
                }
                // ImageIO recognizes the format of a truncated header. Ensure it can
                // actually decode pixels before accepting the only copy of a receipt.
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 64,
                ]
                if CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) != nil {
                    return format
                }
            }
            throw ServiceError.invalid(
                "Fichier illisible. Choisis un PDF non verrouillé, un JPEG, un PNG ou un HEIC.")
        }
    }

    /// The original filename is a label, never a path component.
    public var filename: String { id.uuidString + "." + format.rawValue }
    static let maxBytes = 32 * 1_024 * 1_024

    init(name: String, data: Data) throws {
        self.id = UUID()
        self.name = name
        self.bytes = data.count
        self.sha256 = Self.digest(data)
        self.format = try Format.identify(data)
        try check()
    }

    func check() throws {
        guard (1...Self.maxBytes).contains(bytes), (1...512).contains(name.utf8.count),
            !name.contains("/"), name.rangeOfCharacter(from: .controlCharacters) == nil,
            sha256.utf8.count == 64, sha256.allSatisfy({ "0123456789abcdef".contains($0) })
        else { throw ServiceError.invalid("Nom, intégrité ou taille de justificatif invalide.") }
    }

    func verify(_ data: Data) throws {
        try check()
        guard bytes == data.count, Self.digest(data) == sha256, try Format.identify(data) == format else {
            throw ServiceError.invalid("Le justificatif « \(name) » a été modifié.")
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
