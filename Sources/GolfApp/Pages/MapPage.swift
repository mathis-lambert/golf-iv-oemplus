import Charts
import GolfCore
import SwiftUI
import Tuning

/// Colour of a value between the lowest and the highest of its map: cold, then warm.
private struct Heat {
    let low, high: Double
    private static let stops: [(Double, Double, Double)] = [(0.80, 0.87, 0.95), (0.80, 0.92, 0.84), (0.98, 0.93, 0.72), (0.98, 0.79, 0.62), (0.95, 0.62, 0.58)]
    init(_ values: [[Double]]) {
        let all = values.joined()
        low = all.min() ?? 0
        high = all.max() ?? 1
    }
    func share(_ value: Double) -> Double { high > low ? min(1, max(0, (value - low) / (high - low))) : 0.5 }
    func color(_ value: Double, shade: Double = 1) -> Color {
        let place = share(value) * Double(Self.stops.count - 1), index = min(Self.stops.count - 2, Int(place)), part = place - Double(index)
        let a = Self.stops[index], b = Self.stops[index + 1]
        return Color(.sRGB, red: (a.0 + (b.0 - a.0) * part) * shade, green: (a.1 + (b.1 - a.1) * part) * shade, blue: (a.2 + (b.2 - a.2) * part) * shade)
    }
}

/// Table, surface and curve of one map, with its tools.
struct MapPage: View {
    @Bindable var w: Workshop
    let bench: MapBench
    let map: CalibrationMap
    private enum Mode { case table, surface, curve }
    @State private var mode = Mode.table
    @State private var gaps = false
    @State private var from = MapCell(row: 0, column: 0)
    @State private var to = MapCell(row: 0, column: 0)
    @State private var everywhere = true
    @State private var text = ""
    @FocusState private var typing: Bool
    @FocusState private var gridded: Bool
    private var selection: CellRange { CellRange(from: from, to: to) }
    private var lock: String? { bench.original.lock(of: map) }
    private var twins: [MapTwin] { bench.original.twins(of: map) }
    private var number: Double? { Double(text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{202F}", with: "")) }

    var body: some View {
        let values = map.values(in: bench.draft.firmware), stock = map.values(in: bench.original.firmware)
        Page {
            HStack(alignment: .firstTextBaseline) {
                Text(map.purpose).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 20)
                Text(map.scale.title + (map.scale.unit.isEmpty ? "" : ", " + map.scale.unit)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.steel)
            }
            if let lock { Notice(lock) }
            HStack(spacing: 16) {
                Choice("Vue", $mode, [(.table, "Tableau"), (.surface, "Surface"), (.curve, "Courbe")]).frame(width: 320)
                if mode == .table { Switch("Écarts avec l’original", isOn: $gaps).frame(width: 230) }
                Spacer()
                Text("Bloc \(map.block)").font(.system(size: 13)).foregroundStyle(Theme.steel)
            }
            switch mode {
            case .table: table(values, stock)
            case .surface: MapSurface(values: values, stock: bench.draft.changeCount(in: map) > 0 ? stock : nil).frame(height: 400)
            case .curve: curve(values, stock)
            }
            findings
        } footer: {
            VStack(alignment: .leading, spacing: 10) {
                reading(values, stock)
                if lock == nil { tools }
            }
        }
        .buttonStyle(PlateButton())
        .onAppear {
            if let first = w.maps.focus.first { from = first; to = w.maps.focus.last ?? first; w.maps.focus = [] }
            everywhere = !twins.isEmpty && !twins.contains { $0.relation == .differentAxes }
            gridded = true
        }
    }

    // MARK: Table

    private func table(_ values: [[Double]], _ stock: [[Double]]) -> some View {
        MapGrid(map: map, values: values, stock: stock, gaps: gaps, from: $from, to: $to)
            .focusable().focusEffectDisabled().focused($gridded)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                let step = switch press.key { case .upArrow: (-1, 0); case .downArrow: (1, 0); case .leftArrow: (0, -1); default: (0, 1) }
                let next = MapCell(row: min(map.rowCount - 1, max(0, to.row + step.0)), column: min(map.columnCount - 1, max(0, to.column + step.1)))
                to = next
                if !press.modifiers.contains(.shift) { from = next }
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "+-")) { press in
                guard lock == nil else { return .ignored }
                apply(.percent(press.characters == "+" ? 1 : -1))
                return .handled
            }
            .onKeyPress(characters: .decimalDigits) { press in
                guard lock == nil else { return .ignored }
                text = press.characters
                typing = true
                // The field selects its content when it gets the focus.
                Task { NSApp.keyWindow?.firstResponder.flatMap { $0 as? NSText }.map { $0.selectedRange = NSRange(location: $0.string.count, length: 0) } }
                return .handled
            }
    }

    private func reading(_ values: [[Double]], _ stock: [[Double]]) -> some View {
        let cells = selection.cells
        let now = cells.map { values[$0.row][$0.column] }, before = cells.map { stock[$0.row][$0.column] }
        func span(_ list: [Double]) -> String { map.scale.text(list.min() ?? 0) + (list.count > 1 ? " à " + map.scale.text(list.max() ?? 0) : "") }
        return HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 1) {
                Text(cells.count == 1 ? map.position(of: from) : plural(cells.count, "case")).font(.system(size: 12)).foregroundStyle(Theme.steel)
                Text(span(now)).font(.figure(22))
            }
            if now != before {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Origine").font(.system(size: 12)).foregroundStyle(Theme.steel)
                    Text(span(before)).font(.figure(22)).foregroundStyle(Theme.steel)
                }
            }
            Spacer()
            if lock == nil {
                Button("Annuler", systemImage: "arrow.uturn.backward") { w.maps.edit { $0.undo() } }.keyboardShortcut("z").disabled(bench.draft.undoTitle == nil).help(bench.draft.undoTitle ?? "")
                Button("Rétablir", systemImage: "arrow.uturn.forward") { w.maps.edit { $0.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(bench.draft.redoTitle == nil).help(bench.draft.redoTitle ?? "")
            }
        }.frame(minHeight: 40)
    }

    // MARK: Tools

    private var tools: some View {
        let same = !twins.contains { $0.relation == .differentAxes }
        return HStack(spacing: 8) {
            TextField("Valeur", text: $text, prompt: Text(verbatim: "Valeur").foregroundStyle(Theme.steel.opacity(0.7))).textFieldStyle(.plain).font(.system(size: 15)).focused($typing)
                .padding(.horizontal, 12).frame(width: 88, height: 38).background(Theme.tray, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(typing ? Theme.indigo : .clear, lineWidth: 2))
                .onSubmit { if let number { apply(.set(number)) } }
            Button("Fixer") { number.map { apply(.set($0)) } }.disabled(number == nil)
            Button("Ajouter") { number.map { apply(.add($0)) } }.disabled(number == nil)
            Button("Ajouter %") { number.map { apply(.percent($0)) } }.disabled(number == nil)
            Menu("Façonner") {
                Button("Lisser") { apply(.smooth(0.5)) }
                Button("Interpoler les lignes") { apply(.interpolateRows) }.disabled(selection.columns.count < 3)
                Button("Interpoler les colonnes") { apply(.interpolateColumns) }.disabled(selection.rows.count < 3)
                Button("Interpoler la surface") { apply(.interpolateSurface) }.disabled(selection.rows.count < 2 || selection.columns.count < 2 || max(selection.rows.count, selection.columns.count) < 3)
            }.menuStyle(PlateMenu()).fixedSize()
            Menu("Origine") {
                Button("Ces cases") { apply(.reset) }
                Button("Toute la carte") { w.maps.edit { try $0.reset(map) } }.disabled(bench.draft.changeCount(in: map) == 0)
            }.menuStyle(PlateMenu()).fixedSize()
            Spacer(minLength: 0)
            if !twins.isEmpty {
                Switch("Tous les blocs", isOn: $everywhere).frame(width: 170).disabled(!same)
                    .help(same ? "Le calculateur choisit un bloc selon son codage. Garde-les pareils." : "Les autres blocs ont d’autres axes : modifie-les un par un.")
            }
        }
    }
    private func apply(_ operation: CellOperation) {
        let range = selection
        w.maps.edit { try $0.apply(operation, to: map, range, allBlocks: everywhere) }
        text = ""
        gridded = true
    }

    @ViewBuilder private var findings: some View {
        let list = bench.safety.findings.filter { $0.map == map.address }
        ForEach(list) { finding in
            Button { finding.cells.first.map { from = $0; to = finding.cells.last ?? $0 }; mode = .table } label: { Notice(finding.message, finding.severity.tone) }.buttonStyle(.plain)
        }
    }

    // MARK: Curve

    private func curve(_ values: [[Double]], _ stock: [[Double]]) -> some View {
        // Along the columns when there are several, else down the rows.
        let along = map.columnCount > 1
        let axis = (along ? map.columns : map.rows)?.values ?? []
        let line = along ? values[to.row] : values.map { $0[0] }, before = along ? stock[to.row] : stock.map { $0[0] }
        return VStack(alignment: .leading, spacing: 8) {
            if along, let rows = map.rows {
                HStack {
                    Button("Ligne précédente", systemImage: "chevron.up") { to = MapCell(row: max(0, to.row - 1), column: to.column); from = to }.disabled(to.row == 0)
                    Button("Ligne suivante", systemImage: "chevron.down") { to = MapCell(row: min(map.rowCount - 1, to.row + 1), column: to.column); from = to }.disabled(to.row == map.rowCount - 1)
                    Text(rows.labels[to.row]).font(.figure(20))
                }.buttonStyle(RoundButton())
            }
            Chart {
                ForEach(axis.indices, id: \.self) { LineMark(x: .value("Axe", axis[$0]), y: .value("Origine", before[$0]), series: .value("Courbe", "Origine")).foregroundStyle(Theme.steel).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
                ForEach(axis.indices, id: \.self) { LineMark(x: .value("Axe", axis[$0]), y: .value("Valeur", line[$0]), series: .value("Courbe", "Modifié")).foregroundStyle(Theme.ink).lineStyle(StrokeStyle(lineWidth: 2.5)) }
                ForEach(axis.indices, id: \.self) { PointMark(x: .value("Axe", axis[$0]), y: .value("Valeur", line[$0])).foregroundStyle(line[$0] == before[$0] ? Theme.ink : Theme.indigo) }
            }
            .chartXAxisLabel(((along ? map.columns : map.rows)?.scale).map { $0.title + ", " + $0.unit } ?? "").chartYScale(domain: .automatic(includesZero: false)).chartXScale(domain: (axis.min() ?? 0)...max(axis.max() ?? 1, (axis.min() ?? 0) + 1)).frame(height: 340)
        }
    }
}

/// Heat table. Drawn in one pass, so that dragging a selection stays fluid.
struct MapGrid: View {
    let map: CalibrationMap
    let values, stock: [[Double]]
    let gaps: Bool
    @Binding var from: MapCell
    @Binding var to: MapCell
    private static let edge = 66.0, top = 24.0, height = 23.0
    private var width: Double { max(46, min(72, (856 - Self.edge) / Double(map.columnCount))) }
    private var size: CGSize { CGSize(width: Self.edge + width * Double(map.columnCount), height: Self.top + Self.height * Double(map.rowCount)) }
    private func bare(_ value: Double, _ scale: MapScale, sign: Bool = false) -> String {
        value.formatted(.number.precision(.fractionLength(scale.digits)).sign(strategy: sign ? .always(includingZero: false) : .automatic).locale(fr))
    }
    var body: some View {
        let heat = Heat(stock), range = CellRange(from: from, to: to)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                if let rows = map.rows { Label(rows.scale.title + ", " + rows.scale.unit, systemImage: "arrow.down") }
                if let columns = map.columns { Label(columns.scale.title + ", " + columns.scale.unit, systemImage: "arrow.right") }
            }.font(.system(size: 12)).foregroundStyle(Theme.steel)
            ScrollView(.horizontal, showsIndicators: size.width > 856) {
                Canvas { context, _ in
                    let small = Font.system(size: 11, weight: .semibold).monospacedDigit()
                    if let columns = map.columns {
                        for (column, value) in columns.values.enumerated() {
                            context.draw(Text(bare(value, columns.scale)).font(small).foregroundStyle(range.columns.contains(column) ? Theme.indigo : Theme.steel), at: CGPoint(x: Self.edge + width * (Double(column) + 0.5), y: Self.top / 2))
                        }
                    }
                    for row in values.indices {
                        let y = Self.top + Self.height * Double(row)
                        if let rows = map.rows { context.draw(Text(bare(rows.values[row], rows.scale)).font(small).foregroundStyle(range.rows.contains(row) ? Theme.indigo : Theme.steel), at: CGPoint(x: Self.edge - 8, y: y + Self.height / 2), anchor: .trailing) }
                        for column in values[row].indices {
                            let value = values[row][column], gap = value - stock[row][column], changed = gap != 0
                            let box = CGRect(x: Self.edge + width * Double(column), y: y, width: width - 1, height: Self.height - 1)
                            context.fill(Path(box), with: .color(gaps ? (gap > 0 ? Theme.red.opacity(0.22) : gap < 0 ? Theme.indigo.opacity(0.2) : Theme.tray) : heat.color(value)))
                            context.draw(Text(gaps ? (changed ? bare(gap, map.scale, sign: true) : "·") : bare(value, map.scale)).font(.system(size: 12, weight: changed ? .heavy : .regular).monospacedDigit()).foregroundStyle(Theme.ink), at: CGPoint(x: box.midX, y: box.midY))
                            // A corner mark, so that a change does not rest on weight alone.
                            if changed, !gaps {
                                context.fill(Path { $0.move(to: CGPoint(x: box.maxX - 7, y: box.minY)); $0.addLine(to: CGPoint(x: box.maxX, y: box.minY)); $0.addLine(to: CGPoint(x: box.maxX, y: box.minY + 7)) }, with: .color(Theme.indigo))
                            }
                        }
                    }
                    let frame = CGRect(x: Self.edge + width * Double(range.columns.lowerBound), y: Self.top + Self.height * Double(range.rows.lowerBound), width: width * Double(range.columns.count) - 1, height: Self.height * Double(range.rows.count) - 1)
                    context.stroke(Path(frame), with: .color(Theme.indigo), lineWidth: 2.5)
                }
                .frame(width: size.width, height: size.height).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    if drag.translation == .zero { let cell = cell(drag.startLocation); if NSEvent.modifierFlags.contains(.shift) { to = cell } else { from = cell; to = cell } } else { to = cell(drag.location) }
                })
                .accessibilityLabel("Tableau de \(map.rowCount) lignes et \(map.columnCount) colonnes")
                .accessibilityValue(map.position(of: to) + ", " + map.scale.text(values[to.row][to.column]))
            }
        }
    }
    private func cell(_ point: CGPoint) -> MapCell {
        MapCell(row: min(map.rowCount - 1, max(0, Int((point.y - Self.top) / Self.height))), column: min(map.columnCount - 1, max(0, Int((point.x - Self.edge) / width))))
    }
}

/// The map as a relief. Drag to turn it. The original stays as a wire mesh.
struct MapSurface: View {
    let values: [[Double]]
    let stock: [[Double]]?
    @State private var turn = -0.7
    @State private var tilt = 0.6
    @State private var start: (Double, Double)?
    var body: some View {
        Group {
            if values.count > 1, values[0].count > 1 {
                Canvas { context, size in draw(&context, size) }
                    .contentShape(Rectangle())
                    .gesture(DragGesture().onChanged { drag in
                        let origin = start ?? (turn, tilt)
                        start = origin
                        turn = origin.0 + drag.translation.width * 0.008
                        tilt = min(1.45, max(0.08, origin.1 + drag.translation.height * 0.006))
                    }.onEnded { _ in start = nil })
                    .background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Relief de la carte")
            } else { Text("Cette carte n’a qu’un axe. La courbe la montre mieux.").font(.system(size: 14)).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let heat = Heat((stock ?? values) + values), rows = values.count, columns = values[0].count
        let scale = min(size.width * 0.65, size.height * 0.8)
        // On screen, and how far from the eye.
        func place(_ row: Int, _ column: Int, _ value: Double) -> (CGPoint, Double) {
            let x = Double(column) / Double(columns - 1) - 0.5, y = Double(row) / Double(rows - 1) - 0.5, z = (heat.share(value) - 0.5) * 0.55
            let a = x * cos(turn) - y * sin(turn), b = x * sin(turn) + y * cos(turn)
            return (CGPoint(x: size.width / 2 + a * scale, y: size.height / 2 + (b * sin(tilt) - z * cos(tilt)) * scale), b * cos(tilt) + z * sin(tilt))
        }
        var tiles = [(path: Path, depth: Double, value: Double, shade: Double)]()
        for row in 0..<rows - 1 {
            for column in 0..<columns - 1 {
                let corners = [(row, column), (row, column + 1), (row + 1, column + 1), (row + 1, column)]
                let points = corners.map { place($0.0, $0.1, values[$0.0][$0.1]) }
                let path = Path { $0.addLines(points.map(\.0)); $0.closeSubpath() }
                let slope = heat.share(values[row][column + 1]) - heat.share(values[row][column])
                tiles.append((path, points.map(\.1).reduce(0, +), corners.map { values[$0.0][$0.1] }.reduce(0, +) / 4, min(1, max(0.78, 0.94 - slope))))
            }
        }
        for tile in tiles.sorted(by: { $0.depth < $1.depth }) {
            context.fill(tile.path, with: .color(heat.color(tile.value, shade: tile.shade)))
            context.stroke(tile.path, with: .color(Theme.ink.opacity(0.35)), lineWidth: 0.6)
        }
        guard let stock else { return }
        var mesh = Path()
        for row in 0..<rows { mesh.addLines((0..<columns).map { place(row, $0, stock[row][$0]).0 }) }
        for column in 0..<columns { mesh.addLines((0..<rows).map { place($0, column, stock[$0][column]).0 }) }
        context.stroke(mesh, with: .color(Theme.indigo.opacity(0.55)), lineWidth: 1)
    }
}
