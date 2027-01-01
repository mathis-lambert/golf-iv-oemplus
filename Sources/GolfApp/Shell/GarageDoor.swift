import SwiftUI

/// The app opens like a workshop, by the sectional door seen behind the car: the light grows under the door while the car loads, then the door goes up.
struct GarageDoor: View {
    let stage: StageModel
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var lift = 0.0
    @State private var glow = 0.0
    @State private var gone = false

    var body: some View {
        if !gone {
            ZStack {
                Panels(lift: still ? 0 : lift, glow: glow).ignoresSafeArea()
                if case .failed(let message) = stage.loading {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("La voiture ne s’affiche pas").font(.display(30))
                        Text(message).font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                        Button("Réessayer") { stage.attempt += 1 }.buttonStyle(PlateButton(.main))
                    }.padding(26).frame(width: 380, alignment: .leading).background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .opacity(still ? 1 - lift : 1)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine).accessibilityLabel("Ouverture de l’atelier")
            .onChange(of: stage.loading, initial: true) { _, state in follow(state) }
        }
    }

    private func follow(_ state: StageModel.Loading) {
        switch state {
        case .reading: withAnimation(.easeOut(duration: 1.6)) { glow = 0.62 }
        case .lighting: withAnimation(.easeOut(duration: 0.5)) { glow = 0.9 }
        case .failed: withAnimation { glow = 0 }
        case .ready:
            withAnimation(.easeOut(duration: 0.25)) { glow = 1 }
            withAnimation(still ? .easeOut(duration: 0.3) : .timingCurve(0.6, 0, 0.16, 1, duration: 1.35).delay(0.2)) { lift = 1 } completion: { gone = true }
        }
    }

    private struct Panels: View, @preconcurrency Animatable {
        var lift: Double
        var glow: Double
        var animatableData: AnimatablePair<Double, Double> {
            get { .init(lift, glow) }
            set { lift = newValue.first; glow = newValue.second }
        }
        private static let count = 5

        var body: some View {
            GeometryReader { frame in
                let size = frame.size, height = size.height / Double(Self.count)
                ZStack(alignment: .top) {
                    ForEach(0..<Self.count, id: \.self) { index in
                        let top = Double(index) * height - lift * (size.height + 60)
                        // Sections turn onto the rail when they reach the ceiling.
                        let seen = min(1, max(0, (top + height) / height))
                        if seen > 0 {
                            section(index, size: size, height: height)
                                .overlay(Color.black.opacity((1 - seen) * 0.55))
                                .scaleEffect(x: 1 + (1 - seen) * 0.03, y: seen, anchor: .top)
                                .offset(y: max(0, top))
                        }
                    }
                    // Daylight of the workshop under the seal.
                    let sill = size.height - lift * (size.height + 60)
                    ZStack {
                        Rectangle().fill(Color(hex: 0x0B0D0C)).frame(height: 12)
                        Capsule().fill(Theme.dawn).frame(width: max(0, size.width * glow), height: 4)
                            .shadow(color: Theme.dawn, radius: 16).shadow(color: Theme.dawn.opacity(0.8), radius: 44)
                    }.frame(width: size.width, height: 12).offset(y: sill - 12)
                }
            }
        }

        private func section(_ index: Int, size: CGSize, height: Double) -> some View {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x5A6E63), Color(hex: 0x3D4F46)], startPoint: .top, endPoint: .bottom)
                Canvas { context, box in
                    for line in 1..<4 {
                        let y = box.height * Double(line) / 4
                        context.fill(Path(CGRect(x: 0, y: y, width: box.width, height: 2)), with: .color(.black.opacity(0.2)))
                        context.fill(Path(CGRect(x: 0, y: y + 2, width: box.width, height: 1)), with: .color(.white.opacity(0.13)))
                    }
                    context.fill(Path(CGRect(x: 0, y: 0, width: box.width, height: 1.5)), with: .color(.white.opacity(0.3)))
                    context.fill(Path(CGRect(x: 0, y: box.height - 4, width: box.width, height: 4)), with: .color(.black.opacity(0.42)))
                }
                if index == 1 { windows(width: size.width, height: height) }
            }
            .frame(width: size.width, height: height)
            // The lettering runs over two sections and leaves with them.
            .overlay(alignment: .top) {
                if index == 2 || index == 3 {
                    Text("GOLF IV").font(.custom("DINCondensed-Bold", fixedSize: height * 1.9)).foregroundStyle(Color(hex: 0xF0E9DA))
                        .fixedSize().frame(height: height * 2).offset(y: (index == 2 ? 0 : -height) + height * 0.16)
                }
            }
            .clipped()
        }

        private func windows(width: Double, height: Double) -> some View {
            HStack(spacing: 22) {
                ForEach(0..<max(4, Int(width / 210)), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(colors: [Theme.dawn.opacity(0.12 + 0.75 * glow), Theme.dawn.opacity(0.05 + 0.5 * glow)], startPoint: .bottom, endPoint: .top))
                        .background(Color(hex: 0x141B18), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: 0x2E3D36), lineWidth: 5))
                }
            }.padding(.horizontal, 40).padding(.vertical, height * 0.2)
        }
    }
}
