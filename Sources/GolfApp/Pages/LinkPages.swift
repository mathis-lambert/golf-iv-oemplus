import Connectors
import GolfCore
import SwiftUI

/// Connector in service, the ones already known, and the way to add another.
struct LinkPage: View {
    @Bindable var w: Workshop
    var body: some View {
        Page {
            if let connector = w.connector { InService(w: w, connector: connector) } else if w.demo {
                Section("En service") {
                    Text("La voiture de démo répond comme une vraie Golf, avec quelques défauts à trouver.").font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    Button("Quitter la démo") { w.use(.none) }.buttonStyle(PlateButton())
                }
            }
            let others = w.links.known.filter { $0 != w.connector && ($0.kind != .kkl || w.ports.contains($0.address)) }
            if !others.isEmpty {
                Section("Déjà utilisés") {
                    VStack(spacing: 2) {
                        ForEach(others) { item in
                            HStack(spacing: 0) {
                                Row(item.name, item.kind.title, symbol: item.kind.symbol, chevron: false) { w.use(.connector(item)); Task { await w.tryLink() } }
                                Button("Oublier \(item.name)", systemImage: "trash") { withAnimation(Theme.motion) { w.forget(item) } }.buttonStyle(RoundButton())
                            }
                        }
                    }.padding(.horizontal, -12)
                }
            }
            Section(w.connector == nil && !w.demo ? "Choisis ton connecteur" : "Changer de connecteur") {
                VStack(spacing: 2) {
                    ForEach(ConnectorKind.allCases, id: \.self) { kind in
                        Row(kind.title, kind.detail, symbol: kind.symbol, tint: Theme.indigo) { w.open(.connect(kind)) }
                    }
                    if !w.demo { Row("Voiture de démo", "Pour découvrir l’app sans rien brancher", symbol: "car", tint: Theme.indigo, chevron: false) { w.use(.demo) } }
                }.padding(.horizontal, -12)
            }
            if !w.vehicle.verified.isEmpty {
                Section("Écriture débloquée") {
                    ForEach(w.vehicle.verified.sorted { $0.key < $1.key }, id: \.key) { address, identity in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(Module.allCases.first { $0.id == address }?.title ?? address).font(.system(size: 14, weight: .semibold))
                                Text(identity).font(.system(size: 12)).foregroundStyle(Theme.steel)
                            }
                            Spacer()
                            Button("Bloquer") { w.vehicle.verified[address] = nil }.buttonStyle(PlateButton())
                        }
                    }
                }
            }
        }
    }
}

private struct InService: View {
    @Bindable var w: Workshop
    let connector: Connector
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: connector.kind.symbol).font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.indigo).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connector.name).font(.system(size: 18, weight: .bold))
                    Text(status).font(.system(size: 13)).foregroundStyle(Theme.steel)
                }
                Spacer(minLength: 0)
                if case .ready(_, let volts?) = w.linkState { Text(volts.formatted(.number.precision(.fractionLength(1)).locale(fr)) + " V").font(.figure(24)) }
            }
            if case .failed(let reason) = w.linkState { Notice(reason, .fault) }
            Abilities(features: connector.kind.features)
            HStack(spacing: 10) {
                Button(w.linkState == .checking ? "Essai…" : "Essayer la liaison") { Task { await w.tryLink() } }
                    .buttonStyle(PlateButton(.main, wide: true)).disabled(w.linkState == .checking || w.drive.recording)
                Button("Retirer") { w.use(.none) }.buttonStyle(PlateButton()).disabled(w.drive.recording)
            }
        }
    }
    private var status: String {
        switch w.linkState {
        case .idle: "Pas encore essayé"
        case .checking: "Recherche du connecteur"
        case .ready(let name, _): "Répond : " + name
        case .failed: "Ne répond pas"
        }
    }
}

/// What a connector does on a Golf IV, and what it cannot.
struct Abilities: View {
    let features: Set<Feature>
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Feature.allCases, id: \.self) { feature in
                let on = features.contains(feature)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: on ? "checkmark" : "minus").font(.system(size: 12, weight: .bold)).foregroundStyle(on ? Theme.green : Theme.steel).frame(width: 18)
                    Text(feature.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? Theme.ink : Theme.steel)
                    Spacer(minLength: 0)
                    if !on { Text("Câble KKL").font(.system(size: 13)).foregroundStyle(Theme.steel) }
                }.accessibilityElement(children: .combine)
            }
        }.padding(14).background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Finds one kind of connector and puts it in service.
struct ConnectPage: View {
    @Bindable var w: Workshop
    let kind: ConnectorKind
    @State private var found = [BluetoothELM.Found]()
    @State private var problem: String?
    @State private var everything = false
    @State private var others = [String]()
    @State private var address = "192.168.0.10:35000"
    @State private var chosen: Connector?

    var body: some View {
        Page {
            Text(advice).font(.system(size: 14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            switch kind {
            case .kkl: list(w.ports.map { Connector(kind: .kkl, name: "Câble KKL", address: $0) }, empty: "Aucun câble à puce FTDI. Branche-le, il apparaît ici.")
            case .serial: list((w.ports + others).map { Connector(kind: .serial, name: "ELM327 " + label($0), address: $0) }, empty: "Aucun port série. Branche le câble, ou jumelle le boîtier dans les réglages Bluetooth du Mac.")
            case .carly, .bluetooth: wireless
            case .wifi:
                Entry("Adresse et port du boîtier", $address, hint: "192.168.0.10:35000")
                Button("Utiliser cette adresse") { pick(Connector(kind: .wifi, name: "ELM327 Wi-Fi", address: address.trimmingCharacters(in: .whitespaces))) }
                    .buttonStyle(PlateButton(.main, wide: true)).disabled(NetworkELM(address: address.trimmingCharacters(in: .whitespaces)) == nil)
            }
            if let chosen, w.connector == chosen { result }
            Abilities(features: kind.features)
        }
        .task {
            switch kind {
            case .serial: while !Task.isCancelled { others = Ports.others(); try? await Task.sleep(for: .seconds(2)) }
            case .carly, .bluetooth: await listen()
            default: break
            }
        }
    }

    private var advice: String {
        switch kind {
        case .kkl: "Un câble USB à puce FTDI FT232, le même que pour VCDS-Lite et VAG-COM 409.1. macOS le reconnaît sans pilote. C’est le seul qui ouvre tous les calculateurs d’une Golf IV."
        case .carly: "Branche le Carly sur la prise OBD, contact mis, et ferme son application sur le téléphone : il n’accepte qu’une connexion à la fois."
        case .bluetooth: "Branche le boîtier, contact mis. Il apparaît ici s’il est en Bluetooth basse consommation. Un boîtier plus ancien, qui demande un code, se jumelle dans les réglages du Mac puis se choisit dans ELM327 USB."
        case .serial: "Choisis le port de ton câble. L’app trouve seule sa vitesse."
        case .wifi: "Connecte le Mac au réseau créé par le boîtier, souvent nommé WiFi_OBDII, puis vérifie son adresse."
        }
    }
    private func label(_ path: String) -> String { path.replacingOccurrences(of: "/dev/cu.", with: "") }

    @ViewBuilder private func list(_ items: [Connector], empty: String) -> some View {
        if items.isEmpty { Notice(empty) } else {
            VStack(spacing: 2) { ForEach(items) { item in line(item, label(item.address)) } }.padding(.horizontal, -12)
        }
    }
    private func line(_ item: Connector, _ detail: String) -> some View {
        Row(title: item.name, detail: detail, symbol: w.connector == item ? "checkmark.circle.fill" : item.kind.symbol, tint: w.connector == item ? Theme.green : Theme.indigo, chevron: false) { pick(item) } trailing: {
            if w.connector == item { Text("En service") }
        }
    }

    @ViewBuilder private var wireless: some View {
        if let problem {
            Notice(problem, .fault)
            Button("Chercher à nouveau") { Task { await listen() } }.buttonStyle(PlateButton())
        } else {
            let right = found.filter { kind == .carly ? $0.carly : $0.likely && !$0.carly }
            let list = everything ? found : right
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text(right.isEmpty ? "Recherche autour du Mac" : "Clique sur ton boîtier").font(.system(size: 14, weight: .semibold))
            }
            if !list.isEmpty {
                VStack(spacing: 2) {
                    ForEach(list) { item in
                        line(Connector(kind: kind, name: item.name, address: item.id.uuidString), item.strength > -60 ? "Tout près" : item.strength > -80 ? "À portée" : "Loin")
                    }
                }.padding(.horizontal, -12)
            }
            if found.count > right.count {
                Button(everything ? "Montrer les boîtiers probables" : "Le mien n’est pas dans la liste") { withAnimation(Theme.motion) { everything.toggle() } }.buttonStyle(PlateButton())
            }
        }
    }
    private func listen() async {
        problem = nil
        do { for try await list in BluetoothELM.nearby() { withAnimation(Theme.motion) { found = list } } } catch { problem = error.localizedDescription }
    }
    private func pick(_ item: Connector) {
        chosen = item
        w.use(.connector(item))
        Task { await w.tryLink() }
    }
    @ViewBuilder private var result: some View {
        switch w.linkState {
        case .checking: HStack(spacing: 12) { ProgressView().controlSize(.small); Text("Essai de la liaison").font(.system(size: 14, weight: .semibold)) }
        case .ready(let name, let volts):
            Notice("Il répond : \(name)" + (volts.map { ", " + $0.formatted(.number.precision(.fractionLength(1)).locale(fr)) + " V sur la prise." } ?? "."), .good)
            Button("Contrôler le moteur") { w.path = [.diagnostic, .checkup] }.buttonStyle(PlateButton(.main, wide: true))
        case .failed(let reason): Notice(reason, .fault)
        case .idle: EmptyView()
        }
    }
}

/// Every car of the owner. Changing car changes the whole app.
struct CarsPage: View {
    @Bindable var w: Workshop
    @State private var leaving: CarCard?
    var body: some View {
        Page {
            VStack(spacing: 2) {
                ForEach(w.fleet.cars) { car in
                    let on = car.id == w.fleet.active
                    HStack(spacing: 0) {
                        Row(title: car.name, detail: car.summary.isEmpty ? "Moteur à préciser" : car.summary, symbol: "car.side.fill", tint: Color(hex: car.rgb), chevron: false) { w.select(car) } trailing: {
                            if on { Label("Affichée", systemImage: "checkmark").foregroundStyle(Theme.green) }
                        }
                        if car.folder != nil {
                            Button("Supprimer \(car.name)", systemImage: "trash") { leaving = car }.buttonStyle(RoundButton())
                        }
                    }
                }
            }.padding(.horizontal, -12).disabled(!w.canTransfer)
            Text("Rapports, copies, trajets, carnet, réparations et cartographies restent dans le dossier de chaque voiture. Les connecteurs sont communs.")
                .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
        } footer: {
            Button("Ajouter une voiture") { w.addCar() }.buttonStyle(PlateButton(.main, wide: true)).disabled(!w.canTransfer)
        }
        .confirmationDialog("Supprimer « \(leaving?.name ?? "") » ?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), presenting: leaving) { car in
            Button("Mettre à la corbeille", role: .destructive) { w.removeCar(car) }
        } message: { _ in Text("Tout son dossier part dans la corbeille du Mac : rapports, copies, trajets, factures et cartographies.") }
    }
}
