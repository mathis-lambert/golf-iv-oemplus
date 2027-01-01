import Foundation

public enum ExportError: Error, Sendable, LocalizedError, Equatable {
    case readOnly(String)
    case nothingToExport
    case singleReading
    case project(ProjectError)
    case blocked([SafetyFinding])
    case unacknowledged([SafetyFinding])
    /// An internal proof failed. Nothing was written.
    case proof(String)
    case wouldReplaceOriginal
    case writeFailed(String)
    case readBackDiffers

    public var errorDescription: String? {
        switch self {
        case .readOnly(let reason): reason
        case .nothingToExport: "Cette version est identique à l’origine : il n’y a rien à exporter."
        case .singleReading: "Une seule lecture du calculateur ne suffit pas. Relis-le et confirme que les deux fichiers sont identiques."
        case .project(let error): error.errorDescription
        case .blocked(let findings):
            "Export refusé. \(findings.count == 1 ? "Un contrôle bloque" : "\(findings.count) contrôles bloquent") : \(Set(findings.map(\.rule.title)).sorted().joined(separator: ", "))."
        case .unacknowledged(let findings): "Lis et accepte d’abord les \(findings.count) points à vérifier."
        case .proof(let detail): "Export annulé par sécurité : \(detail) Aucun fichier n’a été écrit."
        case .wouldReplaceOriginal: "Cet emplacement contient ton fichier d’origine. Choisis un autre nom : l’original ne doit jamais être remplacé."
        case .writeFailed(let reason): "Le fichier n’a pas pu être écrit. \(reason)"
        case .readBackDiffers: "Le fichier relu ne correspond pas à ce qui a été écrit. Il a été retiré : vérifie le disque."
        }
    }
}

/// A verified file, ready to be written.
public struct Export: Sendable {
    public let firmware: Firmware
    public let sha256: String
    public let originalSHA256: String
    /// Checksum regions that were recomputed.
    public let repaired: [Range<Int>]
    public let safety: SafetyReport
    /// Plain text to keep next to the file.
    public let summary: String

    public init(
        _ revision: Revision, of project: Project, on original: Calibration, turbo: Turbocharger = .unknown,
        acceptWarnings: Bool = false, date: Date = Date()
    ) throws(ExportError) {
        if let reason = original.restrictions.first { throw .readOnly(reason) }
        guard let variant = original.checksum.variant, variant != .y2002 else {
            throw .readOnly(original.checksum.restriction ?? "Sommes de contrôle inconnues.")
        }
        guard project.isConfirmed(for: original) else { throw .singleReading }
        let edited: Firmware
        do { edited = try project.replay(revision, on: original) } catch { throw .project(error) }
        let changes = revision.changes.filter { $0.old != $0.new }
        if changes.isEmpty { throw .nothingToExport }

        safety = Safety.check(edited, against: original, turbo: turbo)
        guard safety.allowsExport else { throw .blocked(safety.blocks) }
        guard acceptWarnings || safety.warnings.isEmpty else { throw .unacknowledged(safety.warnings) }

        var output = edited
        repaired = Checksum.repair(&output, changed: changes.map { $0.address..<$0.address + 2 }, variant: variant)
        try Self.prove(output, original, changes, repaired, variant)
        firmware = output
        sha256 = output.sha256
        originalSHA256 = original.sha256
        summary = Self.summary(output, original, revision, project, safety, repaired, turbo, date)
    }

    /// Reads the result again from scratch and compares it with the original, byte for byte.
    static func prove(
        _ output: Firmware, _ original: Calibration, _ changes: [CellChange], _ repaired: [Range<Int>],
        _ variant: ChecksumVariant
    ) throws(ExportError) {
        let result: Calibration
        do { result = try Calibration(output.data) } catch { throw .proof("le fichier produit est illisible.") }
        guard result.checksum.variant == variant, result.isEditable else {
            throw .proof("les sommes de contrôle ne sont pas toutes justes.")
        }
        guard result.maps == original.maps, result.blocks == original.blocks, result.identity == original.identity else {
            throw .proof("la structure des cartes a changé.")
        }
        let allowed = Set(changes.flatMap { [$0.address, $0.address + 1] })
            .union(repaired.flatMap { Array($0.upperBound - 4..<$0.upperBound) })
        for address in original.firmware.differences(with: output).joined() where !allowed.contains(address) {
            throw .proof("l’octet \(address.hex) a changé sans raison.")
        }
        for change in changes where output.signed(change.address) != change.new {
            throw .proof("une modification manque à \(change.address.hex).")
        }
        for range in original.protected where output.bytes[range] != original.firmware.bytes[range] {
            throw .proof("le programme du calculateur a changé.")
        }
    }

    /// Writes atomically, then reads the file again.
    public func write(to url: URL) throws(ExportError) {
        if let present = try? Data(contentsOf: url), Firmware.hash(present) == originalSHA256 { throw .wouldReplaceOriginal }
        do { try firmware.data.write(to: url, options: .atomic) } catch { throw .writeFailed(error.localizedDescription) }
        guard let written = try? Data(contentsOf: url, options: .uncached), written == firmware.data else {
            try? FileManager.default.removeItem(at: url)
            throw .readBackDiffers
        }
    }

    public func verify(readBack: Data) -> ReadBack {
        judge(readBack: readBack, against: firmware, originalSHA256: originalSHA256)
    }

    private static func summary(
        _ output: Firmware, _ original: Calibration, _ revision: Revision, _ project: Project, _ safety: SafetyReport,
        _ repaired: [Range<Int>], _ turbo: Turbocharger, _ date: Date
    ) -> String {
        let identity = original.identity
        var lines = ["Projet : \(project.name)", "Version : \(revision.name)"]
        if !revision.note.isEmpty { lines.append("Note : \(revision.note)") }
        lines += [
            "Exporté le \(date.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: MapScale.french)))", "",
            "Référence : \(identity.reference ?? "absente")", "Logiciel : \(identity.softwareNumber ?? "absent")",
            "Calculateur : \(identity.hardwareNumber ?? "absent")",
            "Empreinte d’origine : \(original.sha256)", "Empreinte exportée : \(output.sha256)", "Turbo déclaré : \(turbo.title)",
            "Sommes de contrôle recalculées : \(repaired.map { "\($0.lowerBound.hex) à \(($0.upperBound - 1).hex)" }.joined(separator: ", "))",
        ]
        if identity.isDemo { lines += ["", "FICHIER DE DÉMONSTRATION. Ne l’écris jamais dans une voiture."] }
        lines += ["", "Changements"]
        for change in Comparison(original, output).maps {
            let map = change.map
            lines.append("Bloc \(map.block), \(map.title), \(map.address.hex) : \(change.cells.count) \(change.cells.count > 1 ? "cases" : "case")")
            for cell in change.cells {
                lines.append("  \(map.position(of: cell.cell)) : \(map.scale.text(cell.before)) → \(map.scale.text(cell.after))")
            }
        }
        lines += ["", "Points à vérifier"]
        lines += safety.warnings.isEmpty ? ["Aucun."] : safety.warnings.map { "\($0.mapTitle), bloc \($0.block ?? 0) : \($0.message)" }
        lines += [
            "", "Ce fichier ne convient qu’à la voiture dont vient l’original. Après l’écriture, relis le calculateur et compare.",
            "Une reprogrammation est une transformation du véhicule : elle doit être déclarée, y compris à ton assurance.",
        ]
        return lines.joined(separator: "\n") + "\n"
    }
}

/// What a second reading of the car says about the last write.
public enum ReadBack: Hashable, Sendable {
    case identical
    /// The car still holds the original file.
    case original
    case different(bytes: Int, ranges: [Range<Int>])
    case unreadable(FirmwareError)

    public var isSafe: Bool { self == .identical }
    public var title: String {
        switch self {
        case .identical: "Écriture confirmée"
        case .original: "Rien n’a été écrit"
        case .different: "Écriture incomplète ou différente"
        case .unreadable: "Relecture inexploitable"
        }
    }
    public var message: String {
        switch self {
        case .identical: "Le calculateur contient exactement le fichier exporté, octet pour octet."
        case .original: "Le calculateur contient encore le fichier d’origine. Tu peux recommencer l’écriture."
        case .different(let bytes, let ranges):
            "\(bytes) octets diffèrent, à partir de \((ranges.first?.lowerBound ?? 0).hex). Ne coupe pas le contact et ne démarre pas : relis une seconde fois. Si l’écart reste, réécris le fichier d’origine."
        case .unreadable(let error):
            "\(error.errorDescription ?? "") Cette relecture ne prouve rien : ne coupe pas le contact et relis le calculateur."
        }
    }
}

private func judge(readBack: Data, against expected: Firmware, originalSHA256: String?) -> ReadBack {
    // A blank or swapped reading still differs: name the reason instead of counting bytes.
    let read: Firmware
    do { read = try Firmware(readBack) } catch { return .unreadable(error) }
    if read == expected { return .identical }
    if read.sha256 == originalSHA256 { return .original }
    let ranges = expected.differences(with: read)
    return .different(bytes: Comparison.count(ranges), ranges: ranges)
}

/// Compares a reading made after the write with the exported file.
public func verify(readBack: Data, against exported: Firmware, original: Firmware? = nil) -> ReadBack {
    judge(readBack: readBack, against: exported, originalSHA256: original?.sha256)
}
