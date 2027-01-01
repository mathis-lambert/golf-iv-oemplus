import AppKit
import GolfCore
import SwiftUI

/// Instruments at night, large enough to be read at a glance by the passenger.
struct LiveView: View {
    @Bindable var w: Workshop
    @State private var model = LiveModel()
    @State private var keys: Any?
    /// Name of the mark just placed.
    @State private var placed: String?
    @State private var waiting = [String]()
    @Environment(\.accessibilityReduceMotion) private var still
    private var drive: DriveStore { w.drive }
    private var last: DriveSample? { drive.current?.samples.last }
    private var diesel: Bool { w.vehicle.family.diesel }
    private var red: Double { diesel ? 4_800 : 6_500 }
    private var demo: Bool { drive.current?.header.simulation != nil }
    private var alerts: Set<LiveAlert> { LiveAlert.active(last, red: red, stale: model.stale) }
    private var motion: Animation { still ? .easeOut(duration: 0.15) : .spring(response: 0.55, dampingFraction: 0.86) }

    var body: some View {
        ZStack {
            backdrop
            VStack(spacing: 0) {
                top
                HStack(spacing: 12) {
                    lamps
                    Spacer(minLength: 0)
                    if drive.recording { names.transition(.opacity) }
                }.frame(height: 34).padding(.top, 10)
                GeometryReader { frame in instruments(LiveMetrics(size: frame.size)) }.padding(.top, 10)
            }.padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 24)
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
        .onAppear { model.follow(drive.current); listen() }
        .onDisappear { if let keys { NSEvent.removeMonitor(keys) }; keys = nil }
        .onChange(of: last?.second) {
            model.follow(drive.current)
            // Two marks within the same second: the later one takes the next reading.
            if !waiting.isEmpty { mark(waiting.removeFirst()) }
        }
        .onChange(of: drive.current?.header.id) { _, id in if id != nil { ignite() } }
        .onChange(of: drive.selected?.header.id) { _, id in
            // The finished trip opens by itself.
            if let id, w.place == .live { w.path = [.drive, .trips, .trip(id)] }
        }
        .onChange(of: alerts) { old, new in
            for alert in LiveAlert.allCases where new.contains(alert) && !old.contains(alert) { announce(alert.text(last)) }
        }
        // One wait after each reading, nothing runs in between.
        .task(id: last?.second) {
            model.stale = false
            guard last != nil else { return }
            try? await Task.sleep(for: .seconds(LiveModel.patience))
            if !Task.isCancelled, drive.recording, !drive.stopping { model.stale = true }
        }
    }

    private func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

    private func ignite() {
        waiting = []
        model.follow(drive.current)
        guard !still else { return }
        model.sweeping = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            model.sweeping = false
        }
    }

    /// Key positions, because digits need Shift on a French keyboard.
    private func listen() {
        guard keys == nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let row: [UInt16: LiveLayout] = [18: .dials, 19: .engine, 20: .timer, 83: .dials, 84: .engine, 85: .timer]
            guard let layout = row[event.keyCode], event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            return MainActor.assumeIsolated {
                guard drive.recording, w.error == nil else { return false }
                show(layout)
                return true
            } ? nil : event
        }
    }
    private func show(_ layout: LiveLayout) { withAnimation(motion) { model.layout = layout } }

    // MARK: Frame

    private var backdrop: some View {
        ZStack {
            Theme.night
            RadialGradient(colors: [Color(hex: 0x222C8C), Color(hex: 0x10143F), Theme.night], center: .init(x: 0.5, y: 0.62), startRadius: 0, endRadius: 900)
                .opacity(drive.recording ? 1 : 0.7)
            LinearGradient(colors: [.clear, Theme.needle.opacity(alerts.isDisjoint(with: [.hot, .redline]) ? 0 : 0.28)], startPoint: .center, endPoint: .top)
        }
        .ignoresSafeArea().animation(.easeOut(duration: 0.5), value: drive.recording).animation(.easeOut(duration: 0.3), value: alerts)
    }

    private var top: some View {
        ZStack {
            HStack(spacing: 12) {
                Button("Quitter", systemImage: "chevron.left") {
                    if drive.recording { drive.stop() }
                    w.back()
                }.buttonStyle(NightButton()).keyboardShortcut(.cancelAction)
                .help(drive.recording ? "Arrête et garde le trajet" : "Retour")
                if drive.recording { clockFace.transition(.opacity) }
                Spacer()
                if drive.recording {
                    Button(placed == "" ? "Posé" : "Repère", systemImage: placed == "" ? "checkmark" : "flag.fill") { mark("") }
                        .buttonStyle(NightButton()).keyboardShortcut(.space, modifiers: []).disabled(last == nil || drive.stopping)
                        .help("Marque cet instant du trajet (Espace)")
                    Button("Terminer", systemImage: "stop.fill") { drive.stop() }.buttonStyle(NightButton(strong: true)).disabled(drive.stopping)
                }
            }
            if drive.recording { switcher.transition(.opacity) }
        }.frame(height: 44).animation(.easeOut(duration: 0.3), value: drive.recording)
    }

    private func mark(_ name: String) {
        guard let last, let run = drive.current, !drive.stopping else { return }
        guard run.marks[last.second] == nil else { waiting.append(name); return }
        drive.mark(name)
        guard drive.current?.marks[last.second] != nil else { return }
        announce((name.isEmpty ? "Repère" : name) + ", repère posé")
        placed = name
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if placed == name { placed = nil }
        }
    }

    /// A word for what was just heard or seen, kept with the trip.
    private var names: some View {
        HStack(spacing: 6) {
            ForEach(LiveMark.allCases, id: \.self) { name in
                let on = placed == name.rawValue
                Button { mark(name.rawValue) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: on ? "checkmark" : name.symbol).frame(width: 16)
                        Text(name.rawValue).fixedSize()
                    }
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? Theme.night : Color(hex: 0xFFD37A))
                    .padding(.horizontal, 11).frame(height: 32)
                    .background(Color(hex: 0xFFC24B).opacity(on ? 1 : 0.12), in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).help("Pose un repère « \(name.rawValue) »").accessibilityLabel("Repère " + name.rawValue)
            }
        }.disabled(last == nil || drive.stopping).animation(.easeOut(duration: 0.15), value: placed)
    }

    private var clockFace: some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.needle).frame(width: 9, height: 9).shadow(color: Theme.needle, radius: 5)
            VStack(alignment: .leading, spacing: -1) {
                Text(clock(last?.second ?? 0)).font(.figure(20)).monospacedDigit()
                if demo { Text("Démo").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.glow) }
            }
        }.padding(.leading, 6).accessibilityElement(children: .combine).accessibilityLabel("Durée du trajet")
    }

    private var switcher: some View {
        HStack(spacing: 2) {
            ForEach(LiveLayout.allCases, id: \.self) { layout in
                Button { show(layout) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: layout.symbol).font(.system(size: 14))
                        Text(layout.title).font(.system(size: 14, weight: .semibold)).fixedSize()
                    }
                    .foregroundStyle(model.layout == layout ? .white : Theme.glow)
                    .padding(.horizontal, 13).frame(height: 36)
                    .background { if model.layout == layout { Capsule().fill(Theme.indigo).matchedGeometryEffect(id: "layout", in: space) } }
                    .contentShape(Capsule())
                }.buttonStyle(.plain).help("\(layout.title) (touche \(layout.rawValue))")
                    .accessibilityAddTraits(model.layout == layout ? .isSelected : [])
            }
        }.padding(4).background(.white.opacity(0.08), in: Capsule())
    }
    @Namespace private var space

    /// Dark until they have something to say, like the lamps of the cluster.
    private var lamps: some View {
        HStack(spacing: 10) {
            if drive.recording, last == nil || drive.stopping {
                ProgressView().controlSize(.small)
                Text(drive.stopping ? "Enregistrement du trajet" : "Réveil du calculateur moteur").font(.system(size: 14, weight: .semibold))
            } else if drive.recording {
                ForEach(LiveAlert.allCases, id: \.self) { alert in
                    let on = alerts.contains(alert)
                    HStack(spacing: 8) {
                        Image(systemName: alert.symbol).font(.system(size: 16, weight: .semibold))
                        if on { Text(alert.text(last)).font(.system(size: 14, weight: .bold)).fixedSize().transition(.opacity) }
                    }
                    .foregroundStyle(on ? alert.color : .white.opacity(0.16)).shadow(color: on ? alert.color.opacity(0.8) : .clear, radius: 8)
                    .padding(.horizontal, on ? 14 : 6).frame(height: 32)
                    .background { Capsule().fill(alert.color.opacity(on ? 0.16 : 0)).overlay { Capsule().strokeBorder(alert.color.opacity(on ? 0.7 : 0)) } }
                    .geometryGroup().accessibilityElement(children: .combine).accessibilityHidden(!on)
                }
            }
        }.frame(height: 34).animation(motion, value: alerts)
    }

    // MARK: Instruments

    private func instruments(_ m: LiveMetrics) -> some View {
        let on = drive.recording, layout = on ? model.layout : nil
        let width = m.size.width, half = m.side / 2
        let middle = m.top + half
        let small = min(0.94, m.size.height * 0.80 / m.side)
        return ZStack(alignment: .topLeading) {
            dial(.rpm, m).equatable()
                .scaleEffect(layout == .engine || layout == .timer ? 0.7 : 1)
                .opacity(layout == nil ? 0.55 : layout == .dials ? 1 : 0).accessibilityHidden(layout != .dials)
                .position(x: layout == nil ? m.side * 0.10 : layout == .dials ? half : -half * 0.6, y: middle)
            dial(.speed, m).equatable()
                .scaleEffect(layout == .engine ? 0.7 : layout == .timer ? small : 1)
                .opacity(layout == nil ? 0.55 : layout == .engine ? 0 : 1).accessibilityHidden(layout == nil || layout == .engine)
                .position(x: layout == nil ? width - m.side * 0.10 : layout == .dials ? width - half : layout == .timer ? half * small : width + half * 0.6,
                          y: layout == .timer ? m.size.height / 2 : middle)
            switch layout {
            case .dials: dials(m).transition(appear)
            case .engine: engine(m).transition(appear)
            case .timer:
                LiveTimers(run: drive.current, model: model, demo: demo, m: m)
                    .padding(.leading, m.side * small + 26 * m.u).transition(appear)
            case nil: LiveWait(w: w, m: m).transition(appear)
            }
        }
        .frame(width: m.size.width, height: m.size.height)
        .animation(motion, value: on)
    }

    private var appear: AnyTransition { still ? .opacity : .scale(scale: 0.94).combined(with: .opacity) }

    private func dial(_ signal: DriveSignal, _ m: LiveMetrics) -> LiveDial {
        let fast = signal == .rpm
        return LiveDial(
            value: last?[signal], range: signal.scale(diesel: diesel), step: fast ? 1_000 : 20, minor: fast ? 4 : 2, red: fast ? red : nil,
            high: model.extremes[signal]?.upperBound, title: signal.title, unit: signal.unit, digits: signal.text(last?[signal]),
            divisor: fast ? 1_000 : 1, lit: drive.recording, sweeping: model.sweeping, stale: model.stale, side: m.side)
    }

    private func dials(_ m: LiveMetrics) -> some View {
        VStack(spacing: m.gap) {
            LiveScreen(run: drive.current, model: model, diesel: diesel, m: m)
                .frame(width: min(420 * m.u, m.size.width - m.side * 2 - m.gap * 2), height: m.side * 0.80).frame(height: m.side)
            HStack(spacing: 10 * m.u) {
                ForEach([DriveSignal.pressure, .flow, .load, .coolant, .intake, .volts].filter { last == nil || last?[$0] != nil }, id: \.self) { signal in
                    Button { withAnimation(.easeOut(duration: 0.2)) { model.chosen = signal } } label: {
                        LiveCard(signal: signal, sample: last, extremes: model.extremes[signal], diesel: diesel, m: m, on: model.chosen == signal, stale: model.stale)
                    }.buttonStyle(.plain).help("Affiche la courbe").accessibilityAddTraits(model.chosen == signal ? .isSelected : [])
                }
            }.frame(height: m.tiles)
        }.frame(width: m.size.width, height: m.size.height)
    }

    private func engine(_ m: LiveMetrics) -> some View {
        let side = min(m.size.height * 0.84, m.size.width * 0.42)
        let range = model.extremes[.pressure]
        return HStack(spacing: 20 * m.u) {
            column([.rpm, .flow, .load], m)
            VStack(spacing: 14 * m.u) {
                LiveDial(value: last?[.pressure].map(DriveSignal.pressure.shown), range: DriveSignal.pressure.scale(diesel: diesel), step: 0.5, minor: 5, origin: 0,
                         low: range.map { DriveSignal.pressure.shown($0.lowerBound) }, high: range.map { DriveSignal.pressure.shown($0.upperBound) },
                         title: diesel ? "Pression de turbo" : "Pression d’admission", unit: diesel ? "bar turbo" : "bar", digits: DriveSignal.pressure.text(last?[.pressure]), tint: DriveSignal.pressure.tint,
                         places: 1, lit: true, sweeping: model.sweeping, stale: model.stale, side: side).equatable()
                HStack(spacing: 22 * m.u) {
                    edge("Min", range?.lowerBound, Color(hex: 0x5AC8FF), m)
                    edge("Max", range?.upperBound, Color(hex: 0xFFC24B), m)
                    Text("0 = air ambiant, 1,013 bar").foregroundStyle(Theme.glow).help("Pression mesurée moins la pression normale de l’air. En altitude, le zéro se décale.")
                }.font(.system(size: m.pt(13), weight: .medium)).fixedSize()
            }.frame(width: side)
            column([.coolant, .intake, .speed], m)
        }.frame(width: m.size.width, height: m.size.height)
    }

    private func edge(_ title: String, _ value: Double?, _ color: Color, _ m: LiveMetrics) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title).foregroundStyle(color)
            Text(DriveSignal.pressure.text(value)).font(.figure(m.pt(20))).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }

    private func column(_ signals: [DriveSignal], _ m: LiveMetrics) -> some View {
        VStack(spacing: 14 * m.u) {
            ForEach(signals, id: \.self) { signal in
                LiveCard(signal: signal, sample: last, extremes: model.extremes[signal], diesel: diesel, m: m, tall: true, stale: model.stale)
            }
        }.frame(maxHeight: 660 * m.u)
    }
}

func clock(_ seconds: Int) -> String {
    seconds < 3_600 ? String(format: "%d:%02d", seconds / 60, seconds % 60)
        : String(format: "%d:%02d:%02d", seconds / 3_600, seconds / 60 % 60, seconds % 60)
}

private struct NightButton: ButtonStyle {
    var strong = false
    func makeBody(configuration: ButtonStyleConfiguration) -> some View { Face(strong: strong, configuration: configuration) }
    private struct Face: View {
        let strong: Bool
        let configuration: ButtonStyleConfiguration
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label.font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(height: 44)
                .foregroundStyle(strong ? Theme.night : .white)
                .background(strong ? (over ? .white : Theme.glow) : .white.opacity(over ? 0.18 : 0.09), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle()).opacity(enabled ? 1 : 0.4).scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.14), value: over).onHover { over = $0 }
        }
    }
}
