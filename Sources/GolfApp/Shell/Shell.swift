import GolfCore
import Connectors
import SwiftUI

struct Shell: View {
    @Bindable var w: Workshop
    @Environment(\.accessibilityReduceMotion) private var still

    private var live: Bool { w.place == .live }
    private var column: Double { w.place?.width ?? 448 }

    var body: some View {
        GeometryReader { frame in
            ZStack(alignment: .topLeading) {
                StageView(stage: w.stage, build: w.build).ignoresSafeArea()
                if !live {
                    // Same origin as the 3D view, under the title bar.
                    if w.stage.framing != nil { Viewfinder(stage: w.stage).ignoresSafeArea().transition(.opacity) }
                    Markers(w: w).ignoresSafeArea()
                    Hint(w: w).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).ignoresSafeArea()
                    if w.welcome {
                        Welcome(w: w)
                    } else if let place = w.place {
                        sheet(place).frame(width: column).padding(.top, 64).padding([.leading, .bottom], 16)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    } else {
                        // Behind the menu whatever the camera shows: white letters keep a contrast of 4.5 even over the window in the sun.
                        LinearGradient(stops: [.init(color: Theme.shade.opacity(0.66), location: 0), .init(color: Theme.shade.opacity(0.56), location: 0.5), .init(color: Theme.shade.opacity(0), location: 1)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 760).ignoresSafeArea().allowsHitTesting(false).transition(.opacity)
                        Home(w: w).padding(.top, 76).padding(.leading, 40).transition(.opacity)
                    }
                    if !w.welcome { Bar(w: w).padding(.horizontal, 24).padding(.top, 14) }
                    ControlsDock(w: w)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(20)
                } else {
                    LiveView(w: w).transition(.opacity)
                }
                Toast(w: w)
                if w.finding { FinderPanel(w: w).ignoresSafeArea().transition(still ? .opacity : .opacity.combined(with: .offset(y: -14))) }
                TipLayer().ignoresSafeArea()
                GarageDoor(stage: w.stage)
            }
            .coordinateSpace(.named("shell"))
            .environment(\.accent, w.path.first?.tint(w) ?? Theme.indigo)
            .animation(still ? .easeOut(duration: 0.15) : Theme.motion, value: w.place)
            .animation(still ? nil : Theme.motion, value: w.welcome)
            .animation(.easeOut(duration: 0.16), value: w.finding)
            .onChange(of: w.place) { Tips.shared.hide() }
            .onChange(of: covered(frame.size.width), initial: true) { _, value in w.stage.covered = value }
        }
        .foregroundStyle(Theme.ink)
        .disabled(w.restoring)
        .onAppear { w.keys.listen(w); w.arrive() }
        .onDisappear { w.keys.stop() }
        .task { for await ports in Ports.changes() { w.update(ports: ports) } }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                w.beat()
            }
        }
        .onChange(of: w.drive.recording) { if !w.drive.recording { w.settleLink() } }
        .onChange(of: w.drive.error) { _, value in
            if let value { w.error = value; w.drive.error = nil }
        }
        .alert("Golf IV", isPresented: Binding(get: { w.error != nil }, set: { if !$0 { w.error = nil } })) {
            Button("Fermer") {}
        } message: { Text(w.error ?? "") }
        .alert(w.desk.approval?.title ?? "", isPresented: Binding(get: { w.desk.approval != nil && w.error == nil }, set: { _ in }), presenting: w.desk.approval) { approval in
            Button("Accepter") { w.desk.answer(approval, true) }
            Button("Refuser", role: .cancel) { w.desk.answer(approval, false) }
        } message: { Text($0.detail) }
        .alert("Est-ce bien \(w.vehicle.name) ?", isPresented: Binding(get: { w.stranger != nil && w.error == nil }, set: { if !$0 { w.settle(stranger: false) } })) {
            Button("Ranger quand même") { w.settle(stranger: true) }
            Button("Ne pas ranger", role: .cancel) { w.settle(stranger: false) }
        } message: { Text((w.stranger?.reason ?? "") + " Si c’est une autre voiture, choisis-la d’abord dans Réglages, puis relance la lecture.") }
    }

    private func covered(_ width: Double) -> Double {
        if live { return 0 }
        return min(0.8, ((w.place == nil ? 420 : column) + 16) / max(1, width))
    }

    private func sheet(_ place: Place) -> some View {
        ZStack {
            Sheet(w: w, place: place).id(place)
                .transition(still ? .opacity : .asymmetric(
                    insertion: .offset(x: w.forward ? 60 : -60).combined(with: .opacity),
                    removal: .opacity.animation(.easeOut(duration: 0.12))))
        }
        .frame(maxWidth: .infinity, maxHeight: place.menu.isEmpty ? .infinity : nil)
        .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.16), radius: 26, y: 10)
    }
}

/// Way back, source of the data and settings.
private struct Bar: View {
    @Bindable var w: Workshop
    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
            Crumb(title: w.vehicle.name, last: w.path.isEmpty) { w.path = [] }
            ForEach(Array(w.path.enumerated()), id: \.offset) { index, place in
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.steel)
                Crumb(title: place.title(w), last: index == w.path.count - 1) { w.path = Array(w.path.prefix(index + 1)) }
            }
            }.padding(.horizontal, 14).frame(height: 36).background(Theme.sheet, in: Capsule()).opacity(w.path.isEmpty ? 0 : 1)
            Spacer()
            if let next = w.service.nextReminder, next.state == .overdue || next.state == .soon, w.path.isEmpty {
                Button { w.path = [.service, .due] } label: {
                    Label(next.title + ", " + next.summary, systemImage: "wrench.and.screwdriver.fill").lineLimit(1)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 36).background(next.state.color, in: Capsule())
                }.buttonStyle(.plain)
            }
            Button("Chercher", systemImage: "magnifyingglass") { w.finding = true }.buttonStyle(RoundButton()).tip("Chercher", "Une page, un réglage ou un code défaut. Raccourci ⌘K.")
            LinkPill(w: w)
            Button("Réglages", systemImage: "gearshape") { w.path = [.settings] }.buttonStyle(RoundButton()).help("Réglages")
        }.frame(height: 40)
    }
}

private struct Crumb: View {
    let title: String
    let last: Bool
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: last ? .bold : .medium)).lineLimit(1)
                .foregroundStyle(last ? Theme.ink : over ? Theme.indigo : Theme.steel).padding(.vertical, 6)
        }.buttonStyle(.plain).disabled(last).onHover { over = $0 }
    }
}

struct LinkPill: View {
    @Bindable var w: Workshop
    private var label: (String, Color) {
        switch w.source {
        case .connector(let connector):
            if let unit = w.unit { return ("Connecté · " + unit.module.title, Theme.green) }
            let name = connector.kind.title
            if w.opening != nil || w.scanning || w.checking || w.linkState == .checking { return (name + " écoute", Theme.amber) }
            if case .failed = w.linkState { return (name + " ne répond pas", Theme.red) }
            return (name, connector.kind == .kkl || w.linkState != .idle ? Theme.green : Theme.steel)
        case .demo: return ("Voiture de démo", Theme.indigo)
        case .none: return ("Aucun connecteur", Theme.steel)
        }
    }
    var body: some View {
        Button { w.path = [.settings, .link] } label: {
            HStack(spacing: 8) {
                Circle().fill(label.1).frame(width: 8, height: 8)
                Text(label.0).font(.system(size: 13, weight: .semibold)).contentTransition(.opacity)
            }.padding(.horizontal, 14).frame(height: 36).background(Theme.sheet, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain).tip("Connecteur", "Câble KKL, Carly, ELM327 ou voiture de démo.").animation(.easeOut(duration: 0.2), value: label.0)
    }
}

/// The things an owner comes for.
private struct Home: View {
    @Bindable var w: Workshop
    private var over: Place? { w.pointed }
    /// Height of the capitals, and how far their middle sits from the middle of the line.
    private static let capitals = letters.capHeight
    private static let drop = (letters.ascender + letters.descender - letters.capHeight) / 2
    private static let letters = NSFont(name: "DINCondensed-Bold", size: 58) ?? .boldSystemFont(ofSize: 58)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(w.vehicle.name).font(.system(size: 17, weight: .bold))
            Text(verbatim: w.vehicle.summary + ", " + String(w.build.year)).font(.system(size: 14, weight: .medium)).opacity(0.9)
                .padding(.bottom, 18)
            ForEach(Array(w.preferences.home.enumerated()), id: \.element.id) { index, item in
                let on = over == item.place
                Button { w.open(item.place) } label: {
                    HStack(spacing: 14) {
                        Text(item.place.title(w)).font(.display(58)).frame(height: 58)
                            .opacity(over == nil || on ? 1 : 0.5)
                        if on {
                            Image(systemName: "arrow.right").font(.system(size: 24, weight: .bold)).transition(.offset(x: -16).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                    }.frame(width: 420, alignment: .leading)
                    // In the margin, as tall as the capitals: the word itself never moves.
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2).fill(item.place.tint(w)).brightness(0.22).frame(width: 8, height: Self.capitals)
                            .scaleEffect(y: on ? 1 : 0.2).opacity(on ? 1 : 0).offset(x: -20, y: Self.drop)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint(item.detail).arrives(index)
                .onHover { inside in w.pointed = inside ? item.place : (w.pointed == item.place ? nil : w.pointed) }
            }
            // Fixed height, so nothing moves under the pointer.
            VStack(alignment: .leading, spacing: 10) {
                Text(Place.main.first { $0.place == over }?.detail ?? "Choisis, ou clique directement sur la voiture.")
                    .font(.system(size: 15, weight: .medium)).contentTransition(.opacity)
                if let over {
                    HStack(alignment: .top, spacing: 22) {
                        ForEach(over.facts(w)) { fact in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(fact.value).font(.figure(17)).lineLimit(1)
                                Text(fact.name).font(.system(size: 12, weight: .medium)).opacity(0.75)
                            }
                        }
                    }.id(over).transition(.offset(y: 8).combined(with: .opacity))
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 12)).compositingGroup()
            .frame(width: 440, height: 100, alignment: .topLeading).padding(.top, 12)
        }
        .foregroundStyle(.white).shadow(color: Theme.shade.opacity(0.45), radius: 6)
        .animation(.easeOut(duration: 0.18), value: over)
    }
}

/// Header, content and back key of every page.
private struct Sheet: View {
    @Bindable var w: Workshop
    let place: Place
    @Environment(\.accent) private var accent
    @State private var here = false
    /// Symbol of the page, or of the closest menu that has one.
    private var symbol: String {
        let items = ([Place.diagnostic, .repairs, .program, .drive, .garage, .service, .settings].flatMap(\.menu) + Place.main)
        return w.path.reversed().lazy.compactMap { step in items.first { $0.place == step }?.symbol }.first ?? "gearshape.fill"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button("Retour", systemImage: "chevron.left") { w.back() }.buttonStyle(RoundButton())
                    .keyboardShortcut(.cancelAction).help("Retour")
                Text(place.title(w)).font(.display(36)).lineLimit(1).minimumScaleFactor(0.6).frame(height: 38, alignment: .bottom)
                    .foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.horizontal, 18).frame(height: 74)
            .background {
                accent.overlay(alignment: .trailing) {
                    Image(systemName: symbol).symbolRenderingMode(.monochrome).font(.system(size: 92, weight: .bold)).foregroundStyle(.white).opacity(0.14)
                        .offset(x: here ? 6 : 60).accessibilityHidden(true)
                }.clipped()
            }
            .animation(Theme.motion, value: accent)
            .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { here = true } }
            PageContent(w: w, place: place).id(w.needsUnit(place) ? w.bench : 0)
        }
    }
}

/// Scrolling page with an optional bar of actions that stays visible.
struct Page<Content: View, Footer: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer
    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.content = content()
        self.footer = footer()
    }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if Footer.self != EmptyView.self {
                Rectangle().fill(Theme.edge).frame(height: 1)
                HStack(spacing: 10) { footer }.padding(16)
            }
        }
    }
}
extension Page where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) { self.init(content: content) { EmptyView() } }
}

struct MenuPage: View {
    @Bindable var w: Workshop
    @Environment(\.accent) private var accent
    let place: Place
    var body: some View {
        VStack(spacing: 4) {
                ForEach(Array(place.menu.enumerated()), id: \.element.id) { index, item in
                    Row(title: item.place.title(w), detail: item.detail, symbol: item.symbol, tint: accent, lit: w.pointed == item.place) { inside in
                        w.pointed = inside ? item.place : (w.pointed == item.place ? nil : w.pointed)
                    } action: { w.open(item.place) } trailing: { if let need = item.place.needs, !w.can(need) { Text("Câble KKL") } }
                    .tip(item.place.title(w), item.place.why, facts: item.place.facts(w), beside: true)
                    .arrives(index)
                }
        }.padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 14)
    }
}

/// Labels held on the car, they follow the camera.
private struct Markers: View {
    @Bindable var w: Workshop
    var body: some View {
        ZStack(alignment: .topLeading) {
            // Several faults on the same part are fanned out.
            ForEach(Array(w.stage.pins.enumerated()), id: \.element.id) { index, pin in
                if pin.spot, let point = w.stage.points[pin.id] {
                    Spot(title: pin.title) { w.pressed(pin) }.position(point)
                } else if let point = w.stage.points[pin.id] {
                    let top = CGPoint(x: point.x, y: point.y - 62 - Double(rank(of: pin, at: point, before: index)) * 36)
                    Path { path in path.move(to: point); path.addLine(to: top) }.stroke(pin.tone.color, lineWidth: 2)
                    Circle().fill(pin.tone.color).frame(width: 10, height: 10).position(point)
                    Button { w.pressed(pin) } label: {
                        Text(pin.title).font(.figure(16)).foregroundStyle(.white).padding(.horizontal, 10).frame(height: 30)
                            .background(pin.tone.color, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain).position(top)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(!w.stage.pins.isEmpty)
    }
    /// Labels whose feet are close on the screen are stacked, whatever part they belong to.
    private func rank(of pin: Pin, at point: CGPoint, before index: Int) -> Int {
        w.stage.pins.prefix(index).filter { other in
            guard !other.spot, let foot = w.stage.points[other.id] else { return false }
            return abs(foot.x - point.x) < 5 * Double(pin.title.count + other.title.count) + 24 && abs(foot.y - point.y) < 90
        }.count
    }
}

/// A part of the car waiting to be chosen.
private struct Spot: View {
    let title: String
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Circle().fill(.white).frame(width: 14, height: 14).overlay(Circle().stroke(Theme.indigo, lineWidth: 4))
                .scaleEffect(over ? 1.35 : 1).frame(width: 30, height: 30).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(title)
        .overlay(alignment: .bottom) {
            if over {
                Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).fixedSize()
                    .padding(.horizontal, 10).frame(height: 28).background(Theme.ink, in: RoundedRectangle(cornerRadius: 7)).offset(y: -34).allowsHitTesting(false)
            }
        }
        .zIndex(over ? 1 : 0).onHover { over = $0 }.animation(.easeOut(duration: 0.12), value: over)
    }
}

/// Names the part under the pointer and says what a click will do.
private struct Hint: View {
    @Bindable var w: Workshop
    var body: some View {
        let stage = w.stage
        if let part = stage.hovered {
            VStack(alignment: .leading, spacing: 2) {
                Text(part.name(stage, w.build)).font(.system(size: 13, weight: .bold))
                Label(part.label(stage), systemImage: "cursorarrow.click").font(.system(size: 12, weight: .medium)).opacity(0.85)
            }
            .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.indigo, in: RoundedRectangle(cornerRadius: 9)).shadow(color: .black.opacity(0.2), radius: 10, y: 4)
            .fixedSize().offset(x: stage.pointer.x + 16, y: stage.pointer.y + 16).allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

private struct Toast: View {
    @Bindable var w: Workshop
    var body: some View {
        ZStack {
            if let toast = w.toast {
                Text(toast.text).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(height: 40).background(Theme.ink, in: Capsule())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(2.6))
                        if !Task.isCancelled { w.toast = nil }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 24)
        .animation(Theme.motion, value: w.toast?.id).allowsHitTesting(false)
    }
}
