import AppKit
import GolfCore
import SwiftUI
import UniformTypeIdentifiers

/// Picks an angle, a light and a frame, then saves the picture.
struct PhotoPage: View {
    @Bindable var w: Workshop
    @Environment(\.accent) private var accent
    private static let angles: [(String, String, Shot)] = [
        ("Trois-quarts", "car.side", .hero),
        ("Ras du sol", "road.lanes", Shot([0, 0.6, 0.3], yaw: 0.52, pitch: 0.0, distance: 5.6, field: 38)),
        ("Profil", "arrow.left.and.right", .profile),
        ("Arrière", "car.rear", .rear),
        ("Calandre", "headlight.low.beam", Shot([0.2, 0.62, 1.6], yaw: 0.2, pitch: 0.06, distance: 3.4)),
        ("Roue", "circle.circle", .wheel),
        ("Plongée", "arrow.down.to.line", Shot([0, 0.5, 0], yaw: 0.6, pitch: 0.95, distance: 7.6)),
        ("À bord", "steeringwheel", .driver),
    ]
    private static let formats: [(Double, String)] = [(16.0 / 9, "16:9"), (1.5, "3:2"), (1, "Carré"), (0.8, "4:5"), (9.0 / 16, "9:16")]
    private var format: Binding<Double> {
        let stage = w.stage
        return Binding(get: { stage.framing?.aspect ?? 16.0 / 9 }, set: { stage.frame($0) })
    }
    var body: some View {
        let stage = w.stage
        Page {
            Section("Angle") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(Self.angles, id: \.0) { name, symbol, shot in
                        let on = stage.home == shot
                        Button { stage.look(shot) } label: {
                            VStack(spacing: 7) {
                                Image(systemName: symbol).font(.system(size: 19, weight: .medium)).frame(height: 24)
                                Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            }.foregroundStyle(on ? .white : Theme.ink).frame(maxWidth: .infinity).frame(height: 66)
                                .background(on ? accent : Theme.tray, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                Text("Puis glisse sur la voiture pour tourner, défile pour approcher.").font(.system(size: 13)).foregroundStyle(Theme.steel)
            }
            Section("Format") {
                Choice("Format", format, Self.formats)
            }
            Section("Lumière") {
                Choice("Lumière", Binding(get: { stage.twin.night }, set: { stage.twin.night = $0 }), [(false, "Jour"), (true, "Nuit")])
                Choice("Phares", Binding(get: { stage.twin.beam }, set: { stage.twin.beam = $0 }),
                       [(.off, "Éteints"), (.parking, "Veilleuses"), (.low, "Croisement"), (.high, "Route")])
            }
        } footer: {
            Button("Copier", systemImage: "doc.on.doc") { copy() }.buttonStyle(PlateButton())
            Button("Enregistrer la photo", systemImage: "camera.fill") { save() }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("s")
        }
        .onAppear { if stage.framing == nil { stage.framing = Framing() } }
        .onDisappear { stage.framing = nil }
    }

    private func picture() -> Data? {
        w.stage.flash += 1
        let data = w.stage.shoot()?.representation(using: .png, properties: [:])
        if data == nil { w.error = "La photo n’a pas pu être dessinée. Réessaie avec la qualité Fluide dans Réglages, Affichage." }
        return data
    }
    private func copy() {
        guard let data = picture() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
        w.say("Photo copiée")
    }
    private func save() {
        guard let data = picture() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = w.vehicle.name + ", " + w.build.finish.name.lowercased()
        panel.begin { answer in
            guard answer == .OK, let url = panel.url else { return }
            do { try data.write(to: url, options: .atomic); w.say("Photo enregistrée") } catch { w.error = "Enregistrement impossible. " + error.localizedDescription }
        }
    }
}

/// Viewfinder drawn over the car.
struct Viewfinder: View {
    let stage: StageModel
    @State private var light = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        GeometryReader { room in
            if let framing = stage.framing {
                let frame = framing.rect(size: room.size, covered: stage.covered)
                ZStack(alignment: .topLeading) {
                    Path { path in path.addRect(CGRect(origin: .zero, size: room.size)); path.addRect(frame) }
                        .fill(.black.opacity(0.34), style: FillStyle(eoFill: true))
                    Path { path in
                        for (x, y, h, v) in [(frame.minX, frame.minY, 1.0, 1.0), (frame.maxX, frame.minY, -1, 1), (frame.minX, frame.maxY, 1, -1), (frame.maxX, frame.maxY, -1, -1)] {
                            path.move(to: CGPoint(x: x + 26 * h, y: y)); path.addLine(to: CGPoint(x: x, y: y)); path.addLine(to: CGPoint(x: x, y: y + 26 * v))
                        }
                    }.stroke(.white, style: StrokeStyle(lineWidth: 3, lineJoin: .miter))
                    Rectangle().fill(.white).frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY).opacity(light)
                }
                .animation(still ? nil : Theme.motion, value: framing)
                .onChange(of: stage.flash) {
                    guard !still else { return }
                    light = 0.9
                    withAnimation(.easeOut(duration: 0.5)) { light = 0 }
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
