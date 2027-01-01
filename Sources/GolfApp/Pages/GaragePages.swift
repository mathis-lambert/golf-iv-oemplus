import GolfCore
import SwiftUI

struct PaintPage: View {
    @Bindable var w: Workshop
    var body: some View {
        Page {
            let finish = w.build.finish
            VStack(alignment: .leading, spacing: 2) {
                Text(finish.name).font(.display(30))
                Text("Code \(finish.id), \(finish.sales). Teinte \(finish.surface.rawValue.lowercased()).").font(.system(size: 14)).foregroundStyle(Theme.steel)
            }.contentTransition(.opacity)
            ForEach(Finish.Surface.allCases, id: \.self) { surface in
                Section(surface.rawValue + "s") {
                    Swatches(w: w, finishes: Finish.range.filter { $0.surface == surface })
                }
            }
            Text("Aperçu à l’écran. Le code figure sur l’étiquette du coffre et du carnet, seul le carrossier fait la teinte.")
                .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct WheelsPage: View {
    @Bindable var w: Workshop
    var body: some View {
        let build = $w.garage.current
        let rims = w.build.rims
        Page {
            VStack(spacing: 2) {
                ForEach(Configuration.Rims.allCases, id: \.self) { rim in
                    Row(title: rim.name, detail: "\(rim.tyre(alternate: false).rim) pouces, \(rim.width.formatted(.number.locale(fr)))J ET\(rim.et)",
                        symbol: rim == rims ? "largecircle.fill.circle" : "circle", tint: rim == rims ? Theme.indigo : Theme.steel, chevron: false) {
                        withAnimation(Theme.motion) { w.garage.current.rims = rim; w.garage.current.fitment.et = nil }
                    } trailing: { EmptyView() }
                }
            }.padding(.horizontal, -12)
            Section("Teinte") {
                Choice("Teinte des jantes", Binding(get: { w.build.rimTone ?? 0 }, set: { w.garage.current.rimTone = $0 }), [(0, "Argent"), (1, "Anthracite"), (2, "Bronze")])
            }
            Section("Pneus") {
                Choice("Dimension", build.fitment.alternate, [(false, rims.tyre(alternate: false).label), (true, rims.tyre(alternate: true).label)])
            }
            Section("Déport") {
                Amount("ET de la jante", Binding(get: { w.build.fitment.et ?? rims.et }, set: { w.garage.current.fitment.et = $0 == rims.et ? nil : $0 }), 20...55)
                Amount("Cales avant", build.fitment.front, 0...25, unit: " mm")
                Amount("Cales arrière", build.fitment.rear, 0...25, unit: " mm")
            }
            let front = w.build.fitment.outerLip(rims, frontAxle: true), rear = w.build.fitment.outerLip(rims, frontAxle: false)
            Notice("Bord extérieur à \(signed(front)) mm devant et \(signed(rear)) mm derrière par rapport aux Avus 15 pouces. Vérifie le passage d’aile et l’homologation avant l’achat.")
        }
    }
    private func signed(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always()).locale(fr)) }
}

struct BodyPage: View {
    @Bindable var w: Workshop
    var body: some View {
        let build = $w.garage.current
        Page {
            Choice("Portes", build.five, [(false, "3 portes"), (true, "5 portes")])
            Choice("Boucliers", build.sport, [(false, "Boucliers d’origine"), (true, "Boucliers sport")])
            Section("Accessoires") {
                Choice("Antenne", Binding(get: { w.build.aerial ? (w.build.shortMast == true ? 1 : 0) : 2 }, set: { value in
                    w.garage.current.aerial = value != 2
                    w.garage.current.shortMast = value == 1 ? true : nil
                }), [(0, "Brin long"), (1, "Brin court"), (2, "Sans")])
                Switch("Becquet de hayon", isOn: build.wing)
                Switch("Barres de toit", isOn: build.rack)
                Switch("Essuie-glace arrière", isOn: build.wiper)
            }
            Section("Finitions") {
                Switch("Baguettes latérales", isOn: build.trim)
                Switch("Baguettes peintes", isOn: Binding(get: { w.build.paintedTrim == true }, set: { w.garage.current.paintedTrim = $0 ? true : nil }))
                Switch("Coques de rétroviseur noires", isOn: build.blackCaps)
            }
            Section("Vitres") {
                Amount("Avant", build.glazing.front, 5...95, unit: " %")
                Amount("Arrière", build.glazing.rear, 5...95, unit: " %")
                Amount("Lunette", build.glazing.hatch, 5...95, unit: " %")
                Text("Opacité à l’écran. En France, les vitres avant doivent laisser passer au moins 70 % de la lumière.")
                    .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct CabinPage: View {
    @Bindable var w: Workshop
    var body: some View {
        Page {
            Section("Volant") {
                Choice("Volant", Binding(get: { w.build.wheel == 1 ? 1 : 0 }, set: { w.garage.current.wheel = $0; w.stage.look(.wheelRim) }),
                       [(0, "3 branches"), (1, "4 branches")])
            }
            Section("Combiné") {
                Choice("Combiné", Binding(get: { w.build.instruments ?? .small }, set: { w.garage.current.instruments = $0; w.stage.look(.gauges) }),
                       [(.plain, "Sans écran"), (.small, "Petit écran"), (.large, "Grand écran")])
            }
            Section("Inserts") {
                Choice("Inserts", Binding(get: { w.build.decor ?? 0 }, set: { w.garage.current.decor = $0; w.stage.look(.dashboard) }),
                       [(0, "Bois"), (1, "Alu"), (2, "Noir")])
            }
            Section("Console") {
                Picked("Autoradio", exclusive(["Sony XAV-AX3005DB", "Radio Gamma", "Radio Beta"]),
                       [("", "À préciser"), ("Radio Gamma", "Gamma"), ("Radio Beta", "Beta"), ("Sony XAV-AX3005DB", "Écran tactile")])
                Picked("Climatisation", exclusive(["Climatisation manuelle", "Climatronic"]),
                       [("", "À préciser"), ("Climatisation manuelle", "Manuelle"), ("Climatronic", "Climatronic")])
            }
            Section("Sellerie") {
                Picked("Tissu ou cuir", $w.garage.current.textile, [("À identifier", "À préciser")] + (Configuration.airport + Configuration.motion + Configuration.sports).map { ($0, String($0.dropFirst(5))) })
                Switch("Accoudoir central", isOn: option("Accoudoir central"))
                Switch("Sièges chauffants", isOn: option("Sièges chauffants"))
            }
        }
    }
    private func option(_ name: String) -> Binding<Bool> {
        Binding(get: { w.build.options.contains(name) }, set: { w.garage.current.setOption(name, enabled: $0) })
    }
    private func exclusive(_ names: [String]) -> Binding<String> {
        Binding(get: { names.first(where: w.build.options.contains) ?? "" }, set: { value in
            var next = w.garage.current
            for name in names { next.setOption(name, enabled: name == value) }
            w.garage.current = next
            w.stage.look(.console)
        })
    }
}

struct LightsPage: View {
    @Bindable var w: Workshop
    @State private var vent = Airflow.Zone.center
    var body: some View {
        let twin = Bindable(w.stage).twin
        Page {
            Text("Clique aussi directement sur la voiture : phares, portes, pare-brise.").font(.system(size: 14)).foregroundStyle(Theme.steel)
            Section("Éclairage") {
                Choice("Feux", watched(twin.beam, .nose), [(.off, "Éteints"), (.parking, "Veilleuses"), (.low, "Croisement"), (.high, "Route")])
                Choice("Clignotants", watched(twin.signal, .nose), [(.off, "Éteints"), (.left, "Gauche"), (.right, "Droite"), (.hazard, "Détresse")])
                Switch("Antibrouillards avant", isOn: watched(twin.fog, .nose))
                Switch("Antibrouillard arrière", isOn: watched(twin.rearFog, .rear))
                Switch("Stops", isOn: watched(twin.brakes, .rear))
                Switch("Marche arrière", isOn: watched(twin.reverse, .rear))
                Switch("Plafonnier", isOn: twin.cabin)
            }
            Section("Portes") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                    ForEach(Door.allCases.filter { $0.front || w.build.five }, id: \.self) { door in
                        let open = w.stage.twin[door] > 0
                        Button(open ? "Fermer \(door.title.lowercased())" : door.title) {
                            w.stage.look(Shot([0, 0.7, -0.2], yaw: door.left ? 1.1 : -1.1, pitch: 0.16, distance: 7))
                            w.stage.operate(.door(door))
                        }.buttonStyle(PlateButton(open ? .main : .plain, wide: true))
                    }
                }
            }
            Section("Essuie-glaces") {
                Choice("Avant", watched(twin.sweep, .nose), [(.off, "Arrêt"), (.intermittent, "Interm."), (.normal, "Lent"), (.fast, "Rapide")])
                if w.build.wiper { Switch("Arrière", isOn: watched(twin.rear, .rear)) }
            }
            Section("Aérateurs") {
                Choice("Aérateur", watched($vent, .dashboard), [(.driver, "Conducteur"), (.center, "Centre"), (.passenger, "Passager")])
                Amount("Hauteur", degrees(\.pitch), -9...9, unit: "°")
                Amount("Direction", degrees(\.yaw), -15...15, unit: "°")
                Amount("Molette", degrees(\.opening), 0...44, unit: "°")
            }
        }
    }
    /// Turns the car so the change can be seen.
    private func watched<T>(_ value: Binding<T>, _ shot: Shot) -> Binding<T> {
        Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; if w.stage.shot != shot { w.stage.look(shot) } })
    }
    private func degrees(_ key: WritableKeyPath<Airflow.Setting, Double>) -> Binding<Int> {
        Binding(get: { Int(w.stage.twin.airflow[vent][keyPath: key]) }, set: {
            w.stage.twin.airflow[vent][keyPath: key] = Double($0)
            if !w.stage.twin.inside { w.stage.look(.dashboard) }
        })
    }
}

struct PartsPage: View {
    @Bindable var w: Workshop
    var body: some View {
        @Bindable var stage = w.stage
        Page {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Écarter les pièces").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(stage.assembly.fraction.formatted(.percent.precision(.fractionLength(0)))).font(.figure(17))
                }
                Slider(value: $stage.assembly.amount, in: 0...1).tint(Theme.indigo).accessibilityLabel("Écartement des pièces")
            }
            VStack(spacing: 2) {
                ForEach(AssemblyGroup.allCases, id: \.self) { group in
                    let on = stage.assembly.solo == group
                    Row(title: group.label, detail: on ? group.details : nil, symbol: group.symbol, tint: on ? Theme.indigo : Theme.ink, chevron: false) {
                        withAnimation(Theme.motion) { stage.assembly.solo = on ? nil : group }
                        if !on, stage.assembly.amount == 0 { stage.assembly.amount = 0.5 }
                        aim()
                    } trailing: { if on { Text("Tout voir") } }
                    if on { pieces(group) }
                }
            }.padding(.horizontal, -12)
        } footer: {
            Button("Remonter la voiture") { withAnimation(Theme.motion) { stage.assembly = AssemblyState() }; aim() }
                .buttonStyle(PlateButton(wide: true)).disabled(!stage.assembly.active)
        }
    }
    @ViewBuilder private func pieces(_ group: AssemblyGroup) -> some View {
        @Bindable var stage = w.stage
        Group {
            switch group {
            case .wheels: Picked("Roue", aimed($stage.assembly.corner), [(nil, "Les quatre")] + WheelCorner.allCases.map { ($0, $0.title) })
            case .optics: Picked("Bloc", aimed($stage.assembly.optic), [(nil, "Tous")] + OpticalAssembly.allCases.map { ($0, $0.rawValue) })
            case .interior: Picked("Pièce", aimed($stage.assembly.dashboard), [(nil, "Habitacle complet")] + DashboardPart.allCases.map { ($0, $0.rawValue) })
            default: EmptyView()
            }
        }.padding(.leading, 56).padding(.trailing, 14)
    }
    private func aimed<T>(_ value: Binding<T>) -> Binding<T> { Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; aim() }) }
    private func aim() { w.stage.look(w.stage.assembly.shot) }
}

extension AssemblyState {
    /// Isolated parts are centred on the bay.
    var shot: Shot {
        if let optic { return Shot([0, 0.70, 0], yaw: optic.yaw + 0.45, pitch: 0.18, distance: optic == .centre ? 1.6 : 1.5) }
        if let corner { return Shot([0, 0.73, 0], yaw: corner.left ? 0.9 : -0.9, pitch: 0.14, distance: 2.5) }
        if let dashboard {
            let centre = dashboard.centerPoint
            return Shot([centre.x, centre.z, -centre.y], yaw: .pi + 0.25, pitch: 0.22, distance: dashboard.distance * 1.35)
        }
        return Place.parts.shot
    }
}

extension AssemblyGroup {
    var label: String {
        switch self {
        case .shell: "Caisse"
        case .doors: "Portes"
        case .front: "Avant"
        case .rear: "Arrière"
        case .glass: "Vitrages"
        case .optics: "Optiques"
        case .wheels: "Roues"
        case .interior: "Habitacle"
        }
    }
    var symbol: String {
        switch self {
        case .shell: "car.side"
        case .doors: "car.side.front.open"
        case .front: "car.front.waves.up"
        case .rear: "car.rear"
        case .glass: "window.vertical.closed"
        case .optics: "headlight.low.beam"
        case .wheels: "circle.circle"
        case .interior: "steeringwheel"
        }
    }
    var details: String {
        switch self {
        case .shell: "Soubassement, pavillon et accessoires de toit"
        case .doors: "Panneaux, poignées et rétroviseurs"
        case .front: "Capot, ailes, calandre et bouclier"
        case .rear: "Hayon, emblème et bouclier"
        case .glass: "Pare-brise, vitres latérales et lunette"
        case .optics: "Glaces, réflecteurs et ampoules"
        case .wheels: "Pneu, jante, disque, vis et cache"
        case .interior: "Sièges, volant, console et planche de bord"
        }
    }
}
extension WheelCorner {
    var title: String {
        switch self {
        case .fl: "Avant gauche"
        case .fr: "Avant droite"
        case .rl: "Arrière gauche"
        case .rr: "Arrière droite"
        }
    }
}

struct LooksPage: View {
    @Bindable var w: Workshop
    @State private var name = ""
    @State private var remove: BuildProfile?
    var body: some View {
        Page {
            HStack(alignment: .bottom, spacing: 10) {
                Entry("Enregistrer la voiture affichée", $name, hint: "Projet été")
                Button("Enregistrer") {
                    withAnimation(Theme.motion) { w.garage.projects.insert(BuildProfile(name.trimmingCharacters(in: .whitespaces), w.garage.current), at: 0) }
                    name = ""
                    w.say("Configuration enregistrée")
                }.buttonStyle(PlateButton(.main)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !w.garage.projects.isEmpty {
                Text("Survole une configuration pour la voir, clique pour la garder.").font(.system(size: 13)).foregroundStyle(Theme.steel)
                VStack(spacing: 2) {
                    ForEach(w.garage.projects) { item in
                        HStack(spacing: 4) {
                            Row(title: item.title, detail: item.build.finish.name + ", " + item.build.rims.name, symbol: "circle.fill",
                                tint: Color(hex: item.build.finish.rgb), chevron: false,
                                hover: { inside in w.trying = inside ? item.build : (w.trying == item.build ? nil : w.trying) }) {
                                w.trying = nil
                                w.garage.current = item.build
                                w.say(item.title + " montée")
                            } trailing: { if item.build == w.garage.current { Text("Montée") } }
                            Button("Supprimer \(item.title)", systemImage: "trash") { remove = item }.buttonStyle(RoundButton())
                        }
                    }
                }.padding(.horizontal, -12)
            }
        }
        .onDisappear { w.trying = nil }
        .confirmationDialog("Supprimer « \(remove?.title ?? "") » ?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } })) {
            Button("Supprimer", role: .destructive) { w.garage.projects.removeAll { $0.id == remove?.id } }
        }
    }
}
