import GolfCore
import SwiftUI

/// One view per page.
struct PageContent: View {
    @Bindable var w: Workshop
    let place: Place
    var body: some View {
        switch place {
        case .scan: if w.can(.units) { ScanPage(w: w) } else { CheckupPage(w: w) }
        case .checkup: CheckupPage(w: w)
        case .controls: ControlsPage(w: w)
        case .units: UnitsPage(w: w)
        case .unit(let m): UnitPage(w: w, module: m)
        case .faults(let m): FaultsPage(w: w, module: m)
        case .fault(let m, let f): FaultPage(w: w, module: m, fault: f)
        case .blocks(let m): BlocksPage(w: w, module: m)
        case .basics(let m): BasicsPage(w: w, module: m)
        case .basic(let m, let group): BasicPage(w: w, module: m, group: group)
        case .access(let m): AccessPage(w: w, module: m)
        case .outputs(let m): OutputsPage(w: w, module: m)
        case .info(let m): InfoPage(w: w, module: m)
        case .reports: ReportsPage(w: w)
        case .report(let id): ReportPage(w: w, id: id)
        case .state: StatePage(w: w)
        case .health: HealthPage(w: w)
        case .worklist: WorklistPage(w: w)
        case .declare(let id): DeclarePage(w: w, id: id)
        case .repair(let id): RepairPage(w: w, id: id)
        case .finish(let id): FinishPage(w: w, id: id)
        case .articles: ArticlesPage(w: w)
        case .order(let id): OrderPage(w: w, id: id)
        case .analyses: AnalysesPage(w: w)
        case .analysis(let id):
            if let analysis = w.analysis(id) { AnalysisPage(w: w, analysis: analysis) }
        case .tuning: TuningPage(w: w)
        case .tune(let id): Opened(w: w, id: id) { TunePage(w: w, bench: $0) }
        case .tuneMap(let id, let address): Opened(w: w, id: id) { bench in if let map = bench.original.map(at: address) { MapPage(w: w, bench: bench, map: map) } }
        case .tuneReview(let id): Opened(w: w, id: id) { ReviewPage(w: w, bench: $0) }
        case .tuneVersions(let id): Opened(w: w, id: id) { VersionsPage(w: w, bench: $0) }
        case .tuneExport(let id): Opened(w: w, id: id) { ExportPage(w: w, bench: $0) }
        case .comfort(let m): AdjustmentsPage(w: w, module: m)
        case .channels(let m): ChannelsPage(w: w, module: m)
        case .coding(let m): CodingPage(w: w, module: m)
        case .backups: BackupsPage(w: w)
        case .backup(let id): BackupPage(w: w, id: id)
        case .trips: TripsPage(w: w)
        case .trip(let id): TripPage(w: w, id: id)
        case .paint: PaintPage(w: w)
        case .wheels: WheelsPage(w: w)
        case .body: BodyPage(w: w)
        case .cabin: CabinPage(w: w)
        case .lights: LightsPage(w: w)
        case .parts: PartsPage(w: w)
        case .looks: LooksPage(w: w)
        case .photo: PhotoPage(w: w)
        case .due: DuePage(w: w)
        case .log: LogPage(w: w)
        case .record(let id, let schedule): RecordPage(w: w, id: id, schedule: schedule)
        case .meter: MeterPage(w: w)
        case .vehicle: Page { VehicleForm(w: w) }
        case .cars: CarsPage(w: w)
        case .link: LinkPage(w: w)
        case .connect(let kind): ConnectPage(w: w, kind: kind)
        case .data: DataPage(w: w)
        case .display: DisplayPage()
        case .agents: AgentsPage(w: w)
        case .layout: LayoutPage(w: w)
        case .shortcuts: ShortcutsPage()
        case .dossier: DossierPage(w: w)
        case .live: EmptyView()
        case .diagnostic, .repairs, .program, .drive, .garage, .service, .settings: MenuPage(w: w, place: place)
        }
    }
}

/// Shown wherever the car has to answer and nothing is plugged in.
struct NoLink: View {
    @Bindable var w: Workshop
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Branche la voiture").font(.display(26))
            VStack(alignment: .leading, spacing: 12) {
                step("cable.connector", "Relie ton connecteur à la prise OBD, sous le cendrier ou à gauche du volant")
                step("key", "Mets le contact. Le moteur peut rester arrêté")
                step("checkmark.circle", "Un câble KKL est reconnu seul. Un Carly ou un ELM327 se choisit une fois")
            }
            Button("Choisir mon connecteur") { w.path = [.settings, .link] }.buttonStyle(PlateButton(.main, wide: true))
            Button("Essayer avec la voiture de démo") { w.use(.demo) }.buttonStyle(PlateButton(wide: true))
        }
    }
    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.indigo).frame(width: 24)
            Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The connector in service cannot do this page. Says why, and what it can do instead.
struct Limited: View {
    @Bindable var w: Workshop
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Il faut un câble KKL").font(.display(26))
            Text("Les calculateurs de la Golf IV exigent une réponse à chaque octet, en quelques millièmes de seconde. Un \(w.connector?.kind == .carly ? "Carly" : "ELM327") travaille par messages entiers, il ne peut pas tenir ce dialogue.")
                .font(.system(size: 14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Text("Avec lui, tu as le contrôle du moteur, les instruments et l’enregistrement des trajets.").font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Button("Contrôler le moteur") { w.path = [.diagnostic, .checkup] }.buttonStyle(PlateButton(.main, wide: true))
            Button("Voir les connecteurs") { w.path = [.settings, .link] }.buttonStyle(PlateButton(wide: true))
        }
    }
}

/// Waits for the control unit, then shows the page.
struct Connected<Content: View>: View {
    @Bindable var w: Workshop
    let module: Module
    @ViewBuilder let content: (UnitInfo) -> Content
    var body: some View {
        if w.source == .none {
            Page { NoLink(w: w) }
        } else if !w.can(.units) {
            Page { Limited(w: w) }
        } else if let unit = w.unit, unit.module == module {
            content(unit)
        } else if let message = w.unitError {
            Page {
                Notice(message, .fault)
                Button("Réessayer", systemImage: "arrow.clockwise") { w.reconnect() }.buttonStyle(PlateButton(.main))
            }
        } else {
            Page {
                HStack(spacing: 14) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Réveil du calculateur").font(.system(size: 15, weight: .semibold))
                        Text("L’appel part à 5 bauds, compte quelques secondes.").font(.system(size: 13)).foregroundStyle(Theme.steel)
                    }
                }.padding(.top, 12)
            }
        }
    }
}
