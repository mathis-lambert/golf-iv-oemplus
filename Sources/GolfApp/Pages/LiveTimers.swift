import GolfCore
import SwiftUI

/// Accelerations, timed without touching the Mac.
struct LiveTimers: View {
    let run: DriveRun?
    let model: LiveModel
    let demo: Bool
    let m: LiveMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 16 * m.u) {
            HStack(spacing: 16 * m.u) {
                TimerCard(timer: model.sprint, best: model.best(model.sprint, demo: demo), speed: run?.samples.last?[.speed], tint: Color(hex: 0xFF7A4D), stale: model.stale, m: m)
                TimerCard(timer: model.overtake, best: model.best(model.overtake, demo: demo), speed: run?.samples.last?[.speed], tint: Color(hex: 0x4FE0C4), stale: model.stale, m: m)
            }.frame(height: m.size.height * 0.50)
            attempt
            Label("La vitesse arrive environ une fois par seconde. Un temps est donc juste à une seconde près, parfois deux.", systemImage: "info.circle")
                .font(.system(size: m.pt(13))).foregroundStyle(Color(hex: 0xB9C2FF)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Attempt { let name: String, from: Double, to: Double, result: DriveTimer.Result, tint: Color }
    private var latest: Attempt? {
        let all = [(model.sprint, "0 à 100", Color(hex: 0xFF7A4D)), (model.overtake, "80 à 120", Color(hex: 0x4FE0C4))]
        return all.compactMap { timer, name, tint in timer.results.last.map { Attempt(name: name, from: timer.from, to: timer.to, result: $0, tint: tint) } }
            .max { $0.result.end < $1.result.end }
    }

    @ViewBuilder private var attempt: some View {
        VStack(alignment: .leading, spacing: 8 * m.u) {
            if let latest {
                HStack(alignment: .firstTextBaseline) {
                    Text("Dernière mesure, \(latest.name) km/h").font(.system(size: m.pt(14), weight: .semibold))
                    Spacer()
                    Text(latest.result.text + " s").font(.figure(m.pt(20))).foregroundStyle(latest.tint)
                }.lineLimit(1)
                let span = (latest.result.start - 2)...(latest.result.end + 2)
                LiveCurve(points: (run?.samples ?? []).compactMap { point in point[.speed].map { (second: Double(point.second), value: $0) } }.filter { span.contains($0.second) },
                          span: span, range: max(0, latest.from - 15)...(latest.to + 15),
                          lines: [.init(value: latest.to, label: "\(Int(latest.to))")] + (latest.from > 0 ? [.init(value: latest.from, label: "\(Int(latest.from))")] : []),
                          stops: [latest.result.start, latest.result.end], color: latest.tint, font: m.pt(13))
            } else {
                Text("Aucune mesure pour l’instant").font(.system(size: m.pt(14), weight: .semibold))
                Text("Le chrono part et s’arrête seul, sans toucher au Mac. Une longue levée de pied annule la mesure. Reste dans les limites de la route.")
                    .font(.system(size: m.pt(13))).foregroundStyle(Color(hex: 0xB9C2FF)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .padding(16 * m.u).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(LiveSurface(tint: latest?.tint ?? Theme.glow, radius: 14 * m.u))
        .accessibilityElement(children: .combine)
    }
}

extension DriveTimer.Result {
    var text: String { seconds.formatted(.number.precision(.fractionLength(1)).locale(fr)) }
}

private struct TimerCard: View {
    let timer: DriveTimer
    let best: DriveTimer.Result?
    let speed: Double?
    let tint: Color
    let stale: Bool
    let m: LiveMetrics
    @Environment(\.accessibilityReduceMotion) private var still

    private var state: DriveTimer.State { stale ? .waiting : timer.state }
    private var active: Bool { if case .running = state { true } else { false } }
    private var figure: String {
        switch state {
        case .running(let elapsed): "\(Int(elapsed))"
        case .done(let result): result.text
        default: timer.results.last?.text ?? "–"
        }
    }
    private var status: (String, String) {
        switch state {
        case .waiting: ("circle.dashed", timer.from == 0 ? "Attend l’arrêt complet" : "Attend moins de \(Int(timer.from)) km/h")
        case .ready: ("checkmark.circle.fill", timer.from == 0 ? "Prêt, part au démarrage" : "Prêt, part à \(Int(timer.from)) km/h")
        case .running: ("record.circle", "Mesure en cours")
        case .done(let result): (result == best ? "trophy.fill" : "flag.checkered", result == best ? "Meilleur temps" : "Mesure terminée")
        }
    }
    private var progress: Double {
        switch state {
        case .running: min(1, max(0, ((speed ?? timer.from) - timer.from) / (timer.to - timer.from)))
        case .done: 1
        default: 0
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6 * m.u) {
                Text("\(Int(timer.from)) à \(Int(timer.to))").font(.display(38 * m.u))
                Text("km/h").font(.system(size: m.pt(14), weight: .medium)).foregroundStyle(Theme.glow)
            }
            Label(status.1, systemImage: status.0).font(.system(size: m.pt(13), weight: .semibold)).foregroundStyle(state == .waiting ? Color(hex: 0xB9C2FF) : tint)
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6 * m.u) {
                Text(figure).font(.figure(92 * m.u)).monospacedDigit()
                VStack(alignment: .leading, spacing: 0) {
                    if figure != "–" { Text("s").font(.figure(30 * m.u)) }
                    if !active, let result = timer.results.last { Text("± \(Int(result.margin)) s").font(.system(size: m.pt(13))).foregroundStyle(Theme.glow) }
                }
            }.lineLimit(1).minimumScaleFactor(0.6)
                .background { Ellipse().fill(EllipticalGradient(colors: [tint.opacity(active ? 0.40 : 0.16), .clear])).padding(-30 * m.u) }
            Spacer(minLength: 0)
            Capsule().fill(.white.opacity(0.10)).frame(height: 6 * m.u).overlay {
                GeometryReader { frame in Capsule().fill(tint).frame(width: frame.size.width * progress) }
            }.animation(still ? nil : .easeOut(duration: 0.35), value: progress)
            HStack {
                Text("Record de la session")
                Spacer(minLength: 4)
                Text(best.map { $0.text + " s" } ?? "–").font(.figure(m.pt(18))).foregroundStyle(.white)
            }.font(.system(size: m.pt(13))).foregroundStyle(Color(hex: 0xB9C2FF)).lineLimit(1).padding(.top, 10 * m.u)
        }
        .padding(18 * m.u).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(LiveSurface(tint: tint, on: active, radius: 14 * m.u))
        .animation(.easeOut(duration: 0.3), value: active)
        .accessibilityElement(children: .ignore).accessibilityLabel("Chrono \(Int(timer.from)) à \(Int(timer.to)) kilomètres-heure")
        .accessibilityValue(status.1 + ". " + (figure == "–" ? "Aucun temps" : figure + " secondes") + (best.map { ", record " + $0.text + " secondes" } ?? ""))
    }
}
