import GolfCore
import SwiftUI

/// Generic check of the engine. The same on every connector.
struct CheckupPage: View {
    @Bindable var w: Workshop
    @State private var confirm = false
    var body: some View {
        if w.source == .none {
            Page { NoLink(w: w) }
        } else {
            Page {
                if let check = w.checkup { CheckupView(check: check) { w.open(.fault(.engine, $0)) } } else if !w.checking {
                    Text("L’app demande au moteur ce que lit un garage sur la prise OBD : voyant, défauts, valeurs figées au moment de la panne et tests antipollution.")
                        .font(.system(size: 14)).lineSpacing(2).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                    if !w.demo { Notice("Contact mis. Le moteur peut rester arrêté.") }
                }
                if w.checking {
                    HStack(spacing: 12) { ProgressView().controlSize(.small); Text("Le moteur répond, une question à la fois").font(.system(size: 14, weight: .semibold)) }
                }
                if let error = w.checkError { Notice(error, .fault) }
            } footer: {
                if let check = w.checkup, !check.faults.isEmpty || check.status?.lamp == true {
                    Button("Effacer") { confirm = true }.buttonStyle(PlateButton()).disabled(w.busy || w.checking)
                }
                Button(w.checkup == nil ? "Contrôler le moteur" : "Contrôler à nouveau") { w.startCheckup() }
                    .buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut(.defaultAction).disabled(w.busy || w.checking || w.drive.busy)
            }
            .confirmationDialog("Effacer la mémoire du moteur ?", isPresented: $confirm) {
                Button("Effacer", role: .destructive) { Task { await w.clearCheckup() } }
            } message: {
                Text("Un rapport est gardé avant. L’effacement remet aussi à zéro les tests antipollution : roule une à deux semaines avant un contrôle technique.")
            }
        }
    }
}

struct CheckupView: View {
    let check: OBDReport
    let open: (Fault) -> Void
    var body: some View {
        verdict
        if !check.faults.isEmpty {
            VStack(spacing: 2) { ForEach(check.faults) { fault in FaultRow(fault: fault) { open(fault) } } }.padding(.horizontal, -12)
        }
        if !check.values.isEmpty { Section("Mesures à cet instant") { grid(check.values) } }
        if let fault = check.frozenBy, !check.frozen.isEmpty {
            Section("Au moment du défaut \(fault.standard ?? fault.label)") { grid(check.frozen) }
        }
        if let status = check.status, status.tests.isEmpty {
            Text("Ce moteur n’annonce aucun test antipollution.").font(.system(size: 14)).foregroundStyle(Theme.steel)
        }
        if let tests = check.status?.tests, !tests.isEmpty {
            Section("Tests antipollution") {
                ForEach(tests) { test in
                    HStack(spacing: 10) {
                        Image(systemName: test.done ? "checkmark.circle.fill" : "clock").foregroundStyle(test.done ? Theme.green : Theme.amber)
                        Text(test.title).font(.system(size: 14))
                        Spacer()
                        Text(test.done ? "Terminé" : "En attente").font(.system(size: 13)).foregroundStyle(Theme.steel)
                    }
                }
            }
        }
        if check.vin != nil || check.voltage != nil {
            Section("Voiture") {
                if let vin = check.vin { pair("Numéro de châssis", vin) }
                if let volts = check.voltage { pair("Tension sur la prise", volts.formatted(.number.precision(.fractionLength(1)).locale(fr)) + " V") }
            }
        }
    }
    @ViewBuilder private var verdict: some View {
        if check.stored == nil && check.pending == nil && check.status == nil {
            Notice("Le moteur donne ses mesures mais pas sa mémoire.", .watch)
        } else if check.status?.lamp == true {
            Notice("Le voyant moteur est commandé. \(plural(max(check.faults.count, check.status?.count ?? 0), "défaut")) en mémoire.", .fault)
        } else if !check.faults.isEmpty {
            Notice("\(plural(check.faults.count, "défaut")) en mémoire, voyant éteint.", .watch)
        } else {
            Notice(check.pending == nil ? "Aucun défaut enregistré. Ce moteur ne dit pas s’il en surveille un." : "Aucun défaut enregistré ni en cours de confirmation.", .good)
        }
    }
    private func grid(_ values: [OBDParameter: Double]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(OBDParameter.allCases.filter { values[$0] != nil }, id: \.self) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 12)).foregroundStyle(Theme.steel).lineLimit(1).minimumScaleFactor(0.8)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(values[item]!.formatted(.number.precision(.fractionLength(item.places)).locale(fr))).font(.figure(24))
                        Text(item.unit).font(.system(size: 12))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(11).background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
    private func pair(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).fontWeight(.semibold).textSelection(.enabled) }.font(.system(size: 14))
    }
}
