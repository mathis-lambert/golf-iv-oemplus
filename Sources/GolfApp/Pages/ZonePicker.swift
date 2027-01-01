import GolfCore
import SwiftUI

/// Finds a part of the car by typing its name, a part found there, or by reading the list. The dots on the car do the same.
struct ZonePicker: View {
    @Binding var zone: Zone
    /// The owner chose, the name of the part no longer decides.
    @Binding var chosen: Bool
    @State private var open = false
    @State private var text = ""
    @State private var rank = 0
    @FocusState private var typing: Bool
    private var found: [Zone] { Zone.search(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Où sur la voiture").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.steel)
            VStack(spacing: 0) {
                if open { field } else { closed }
                if open {
                    Rectangle().fill(Theme.edge).frame(height: 1)
                    list
                }
            }
            .background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(open ? Theme.indigo : .clear, lineWidth: 2))
            Text(open ? "« Commodo », « colonne », « rétroviseur » : le nom de la pièce suffit." : "Tu peux aussi cliquer un point sur la voiture.")
                .font(.system(size: 13)).foregroundStyle(Theme.steel)
        }
        .animation(.easeOut(duration: 0.16), value: open)
        // A dot clicked on the car answers the question too.
        .onChange(of: zone) { if open { close() } }
    }

    private var closed: some View {
        Button { open = true; typing = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.indigo)
                Text(zone.title).font(.system(size: 15, weight: .semibold))
                Spacer()
                Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.steel)
            }.padding(.horizontal, 14).frame(height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Où sur la voiture").accessibilityValue(zone.title).accessibilityHint("Ouvre la recherche")
    }
    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.steel)
            TextField("Endroit ou pièce", text: $text, prompt: Text("Endroit ou pièce")).textFieldStyle(.plain).font(.system(size: 15)).focused($typing)
                .onSubmit { if found.indices.contains(rank) { pick(found[rank]) } }
                .onKeyPress(.downArrow) { rank = min(rank + 1, max(0, found.count - 1)); return .handled }
                .onKeyPress(.upArrow) { rank = max(0, rank - 1); return .handled }
                .onKeyPress(.escape) { close(); return .handled }
            Button("Fermer la liste", systemImage: "xmark") { close() }.buttonStyle(BareIcon())
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(height: 44)
        .onChange(of: text) { rank = 0 }
        .onAppear { typing = true; rank = text.isEmpty ? found.firstIndex(of: zone) ?? 0 : 0 }
    }
    private var list: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    if text.isEmpty {
                        ForEach(Zone.Area.allCases, id: \.self) { area in
                            Text(area.rawValue).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.steel).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 3)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(area.zones, id: \.self, content: line)
                        }
                    } else if found.isEmpty {
                        Text("Aucun endroit sous ce nom. Clique plutôt un point sur la voiture.").font(.system(size: 14)).foregroundStyle(Theme.steel).padding(14)
                    } else { ForEach(found, id: \.self, content: line) }
                }.padding(6)
            }
            .frame(height: text.isEmpty ? 264 : min(264, max(54, Double(found.count) * 37 + 12)))
            .onChange(of: rank) { if found.indices.contains(rank) { reader.scrollTo(found[rank]) } }
            .onAppear { reader.scrollTo(zone, anchor: .center) }
        }
    }
    private func line(_ item: Zone) -> some View {
        let on = found.indices.contains(rank) && found[rank] == item
        return Button { pick(item) } label: {
            HStack {
                Text(item.title).font(.system(size: 14, weight: .medium))
                Spacer()
                if item == zone { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
            }
            .foregroundStyle(on ? .white : Theme.ink).padding(.horizontal, 12).frame(height: 36)
            .background(on ? Theme.indigo : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).id(item).accessibilityAddTraits(item == zone ? .isSelected : [])
        .onHover { if $0 { rank = found.firstIndex(of: item) ?? 0 } }
    }
    private func pick(_ item: Zone) {
        chosen = true
        zone = item
        close()
    }
    private func close() { open = false; text = "" }
}
