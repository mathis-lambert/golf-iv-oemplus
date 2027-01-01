import GolfCore
import SwiftUI

extension String { var nonempty: String? { isEmpty ? nil : self } }
extension ArticleStage {
    var symbol: String { switch self { case .toOrder: "cart"; case .ordered: "shippingbox"; case .received: "archivebox"; case .fitted: "checkmark.seal" } }
    var color: Color { switch self { case .toOrder: Theme.amber; case .ordered: Theme.indigo; case .received, .fitted: Theme.green } }
}
extension Article {
    var label: String { name + (quantity > 1 ? " × \(quantity)" : "") }
}
extension Decimal {
    /// As it is typed in a field.
    var typed: String { "\(self)".replacingOccurrences(of: ".", with: ",") }
}
extension Workshop {
    func title(of order: Order) -> String { order.supplier.nonempty ?? "Commande" + (order.number.isEmpty ? "" : " " + order.number) }
    /// Orders the owner can see, the latest first.
    var orders: [Order] {
        let visible = Set(stock.compactMap(\.order))
        return book.orders.filter { visible.contains($0.id) }.sorted { $0.date > $1.date }
    }
    /// Shops already used, to avoid typing them again.
    func suppliers(besides name: String) -> [String] {
        var seen = Set([name, ""])
        return book.orders.sorted { $0.date > $1.date }.map(\.supplier).filter { seen.insert($0).inserted }.prefix(4).map(\.self)
    }
}

struct ArticleRow: View {
    @Bindable var w: Workshop
    let item: Article
    /// Says which repair it serves, where the page does not.
    var named = false
    var staged = true
    let action: () -> Void
    var body: some View {
        let stage = w.book.stage(item)
        let purpose = named ? w.book.repairs.first { $0.id == item.repair }.map { "Pour : " + $0.title } : nil
        HStack(spacing: 0) {
            Row(title: item.label, detail: [item.reference.nonempty, purpose, item.total?.euros].compactMap(\.self).joined(separator: ", ").nonempty,
                symbol: staged ? stage.symbol : nil, tint: stage.color, action: action) { if staged { Text(stage.title).foregroundStyle(stage.color) } }
            if let url = item.link.flatMap(webAddress) {
                Button("Ouvrir la page de \(item.name)", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(url) }.buttonStyle(BareIcon()).help(url.host() ?? "Page de l’article")
            }
        }
    }
}

/// Everything about parts in one place: what to buy, what is on its way, what waits on the shelf.
struct ArticlesPage: View {
    @Bindable var w: Workshop
    @State private var editing: Article?
    var body: some View {
        let wanted = w.articles(.toOrder), shelf = w.articles(.received).filter { $0.repair == nil }
        let orders = w.orders, waiting = orders.filter { !w.book.arrived($0) }, past = orders.filter(w.book.arrived)
        let ticked = w.basket.intersection(wanted.map(\.id)), chosen = ticked.isEmpty ? Set(wanted.map(\.id)) : ticked
        Page {
            if w.stock.isEmpty {
                Text("Aucune pièce").font(.display(26))
                Text("Ajoute une pièce et dis où elle en est : à commander, déjà commandée ou reçue. Tu notes la boutique, le lien et le colis au même endroit.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
            if !wanted.isEmpty {
                Section("À commander") {
                    VStack(spacing: 2) {
                        ForEach(wanted) { item in
                            HStack(spacing: 0) {
                                if wanted.count > 1 { Tick("Choisir \(item.name)", ticked.contains(item.id)) { w.basket.formSymmetricDifference([item.id]) } }
                                ArticleRow(w: w, item: item, named: true, staged: false) { editing = item }
                            }
                        }
                    }.padding(.horizontal, -12)
                    if wanted.count > 1 { Text("Coche celles qui viennent du même vendeur, ou commande tout d’un coup.").font(.system(size: 13)).foregroundStyle(Theme.steel) }
                }
            }
            if !waiting.isEmpty { Section("En route") { ForEach(waiting) { order in Parcel(w: w, order: order) { editing = $0 } } } }
            if !shelf.isEmpty {
                Section("En réserve") { VStack(spacing: 2) { ForEach(shelf) { item in ArticleRow(w: w, item: item) { editing = item } } }.padding(.horizontal, -12) }
            }
            if !past.isEmpty {
                Section("Commandes reçues") {
                    VStack(spacing: 2) {
                        ForEach(past) { order in
                            Row(title: w.title(of: order), detail: plural(w.book.articles(in: order.id).count, "pièce") + ", passée le \(order.date.day)", symbol: "archivebox", tint: Theme.green) { w.open(.order(order.id)) } trailing: {
                                if let total = w.book.total(of: order) { Text(total.euros) }
                            }
                        }
                    }.padding(.horizontal, -12)
                }
            }
        } footer: {
            Button("Ajouter une pièce") { editing = Article() }.buttonStyle(PlateButton(wanted.isEmpty ? .main : .plain, wide: true)).keyboardShortcut("n")
            if !wanted.isEmpty {
                Button(wanted.count == 1 ? "Commander" : "Commander \(plural(chosen.count, "pièce"))") { w.basket = chosen; w.open(.order(nil)) }.buttonStyle(PlateButton(.main, wide: true))
            }
        }
        .sheet(item: $editing) { ArticleSheet(w: w, draft: $0) }
    }
}

private struct Tick: View {
    let title: String
    let on: Bool
    var tint = Theme.indigo
    let action: () -> Void
    init(_ title: String, _ on: Bool, tint: Color = Theme.indigo, action: @escaping () -> Void) {
        self.title = title
        self.on = on
        self.tint = tint
        self.action = action
    }
    var body: some View {
        Button { withAnimation(Theme.motion, action) } label: {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 19)).foregroundStyle(on ? tint : Theme.steel).frame(width: 34, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// An order on its way, with its parts and what to do when it knocks at the door.
private struct Parcel: View {
    @Bindable var w: Workshop
    let order: Order
    let edit: (Article) -> Void
    var body: some View {
        let late = order.expected.map { $0 < Calendar.current.startOfDay(for: .now) } ?? false
        VStack(alignment: .leading, spacing: 2) {
            Row(title: w.title(of: order), detail: order.expected.map { (late ? "En retard, attendue le " : "Attendue le ") + $0.day } ?? "Passée le \(order.date.day)",
                symbol: "shippingbox", tint: late ? Theme.red : Theme.indigo) { w.open(.order(order.id)) } trailing: { if let total = w.book.total(of: order) { Text(total.euros) } }
            ForEach(w.book.articles(in: order.id)) { item in
                Button { edit(item) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.received == nil ? "circle.dotted" : "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(item.received == nil ? Theme.steel : Theme.green)
                        Text(item.label).font(.system(size: 13, weight: .medium))
                        Spacer()
                    }.padding(.leading, 56).padding(.trailing, 14).frame(height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("Ouvre la pièce")
            }
            HStack {
                TrackButton(order: order)
                Button("Tout est arrivé") { withAnimation(Theme.motion) { _ = w.edit { $0.receive(order: order.id) } }; w.say("Pièces reçues") }.buttonStyle(PlateButton())
            }.padding(.leading, 56).padding(.top, 6).padding(.bottom, 12)
        }.background(Theme.tray.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Opens the page of the carrier, or copies a number nobody recognises.
struct TrackButton: View {
    let order: Order
    @State private var copied = false
    var body: some View {
        if let url = order.parcel {
            Button("Suivre le colis", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(url) }.buttonStyle(PlateButton()).help(url.host() ?? "")
        } else if !order.tracking.isEmpty {
            Button(copied ? "Copié" : "Copier le suivi", systemImage: copied ? "checkmark" : "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(order.tracking, forType: .string)
                copied = true
            }.buttonStyle(PlateButton()).help(order.tracking)
        }
    }
}

/// Shop, number, dates and parcel. The same fields wherever an order is written.
struct OrderFields: View {
    @Bindable var w: Workshop
    @Binding var order: Order
    @Binding var shipping: String
    var body: some View {
        let known = w.suppliers(besides: order.supplier)
        Entry("Fournisseur", $order.supplier, hint: "Oscaro, concession, casse")
        if !known.isEmpty { HStack { ForEach(known, id: \.self) { name in Button(name) { order.supplier = name }.buttonStyle(PlateButton()) } } }
        HStack(alignment: .top, spacing: 12) {
            Entry("Numéro de commande", $order.number)
            Entry("Frais de port", $shipping, hint: "6,90")
        }
        Entry("Suivi du colis", $order.tracking, hint: "Numéro ou lien")
        DatePicker("Commandée le", selection: $order.date, in: ...Date.now, displayedComponents: .date).font(.system(size: 15, weight: .semibold))
        Switch("Date d’arrivée annoncée", isOn: Binding(get: { order.expected != nil }, set: { order.expected = $0 ? Calendar.current.date(byAdding: .day, value: 5, to: order.date) : nil }))
        if let expected = order.expected {
            DatePicker("Arrivée", selection: Binding(get: { expected }, set: { order.expected = $0 }), displayedComponents: .date).font(.system(size: 14))
        }
        if !shipping.isEmpty, ServiceInput.cost(shipping) == nil { Notice("Montant invalide. Exemple 49,90 €.", .watch) }
    }
    static func value(_ order: Order, shipping: String) -> Order? {
        var next = order
        next.supplier = order.supplier.trimmingCharacters(in: .whitespaces)
        next.number = order.number.trimmingCharacters(in: .whitespaces)
        next.tracking = order.tracking.trimmingCharacters(in: .whitespaces)
        next.shipping = shipping.isEmpty ? nil : ServiceInput.cost(shipping)
        return !shipping.isEmpty && next.shipping == nil ? nil : next
    }
}

/// One part, from the idea to the shelf. An order is written here too when the part is already bought.
struct ArticleSheet: View {
    @Bindable var w: Workshop
    @State var draft: Article
    /// The page that opened the sheet writes the order itself.
    var plain = false
    var done: (Article) -> Void = { _ in }
    @State private var stage = ArticleStage.toOrder
    @State private var price = ""
    @State private var link = ""
    /// Nil for an order written here.
    @State private var order: UUID?
    @State private var fresh = Order()
    @State private var shipping = ""
    @State private var ready = false
    @Environment(\.dismiss) private var dismiss
    private var known: Bool { w.book.articles.contains { $0.id == draft.id } }
    private var issue: String? {
        if !price.isEmpty, ServiceInput.cost(price) == nil { return "Montant invalide. Exemple 49,90 €." }
        if !link.isEmpty, webAddress(link) == nil { return "Ce lien n’est pas une adresse de page web." }
        return nil
    }
    private var valid: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty && issue == nil && (stage != .ordered || order != nil || OrderFields.value(fresh, shipping: shipping) != nil)
    }
    var body: some View {
        let orders = w.orders.filter { !w.book.arrived($0) || $0.id == draft.order }
        VStack(alignment: .leading, spacing: 0) {
            Text(known ? "Pièce" : "Ajouter une pièce").font(.display(32)).padding(.horizontal, 26).padding(.top, 22).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        Entry("Nom", $draft.name, hint: "Colonne de direction")
                        Entry("Référence constructeur", $draft.reference, hint: "1J1 419 502")
                    }
                    HStack(alignment: .bottom, spacing: 8) {
                        Entry("Lien de l’article", $link, hint: "Colle l’adresse de la page")
                        if let url = webAddress(link) { Button("Ouvrir la page", systemImage: "arrow.up.right.square") { NSWorkspace.shared.open(url) }.buttonStyle(RoundButton()) }
                    }
                    HStack(alignment: .bottom, spacing: 12) {
                        Entry("Prix à l’unité", $price, hint: "89,90")
                        Stepper(value: $draft.quantity, in: 1...99) { Text("Quantité \(draft.quantity)").font(.system(size: 14, weight: .semibold)).monospacedDigit() }.frame(height: 38)
                    }
                    Picked("Pour la réparation", $draft.repair, [(nil, "Aucune")] + w.repairs.filter { w.book.stage($0).open || $0.id == draft.repair }.map { ($0.id, $0.title) })
                    if draft.fitted == nil, !plain {
                        Section("Où elle en est") {
                            Choice("Où elle en est", $stage, [.toOrder, .ordered, .received].map { ($0, $0.title) })
                        }
                        if stage == .ordered {
                            if !orders.isEmpty { Picked("Dans la commande", $order, orders.map { ($0.id, w.title(of: $0) + ", " + $0.date.day) } + [(nil, "Nouvelle commande")]) }
                            if order == nil { OrderFields(w: w, order: $fresh, shipping: $shipping) }
                            else if let found = orders.first(where: { $0.id == order }), !found.tracking.isEmpty { TrackButton(order: found) }
                        }
                    }
                    if let issue { Notice(issue, .watch) }
                }.padding(.horizontal, 26).padding(.bottom, 18)
            }
            Rectangle().fill(Theme.edge).frame(height: 1)
            HStack {
                if known { Button("Supprimer") { if w.edit({ $0.remove(article: draft.id) }) { w.basket.remove(draft.id); dismiss() } }.buttonStyle(PlateButton()) }
                Button("Annuler") { dismiss() }.buttonStyle(PlateButton()).keyboardShortcut(.cancelAction)
                Button("Enregistrer") { save() }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut(.defaultAction).disabled(!valid)
            }.padding(16)
        }
        .frame(width: 540, height: plain ? 420 : stage == .ordered && order == nil ? 660 : 520)
        .background(Theme.sheet).foregroundStyle(Theme.ink).animation(Theme.motion, value: stage).animation(Theme.motion, value: order)
        .onAppear {
            guard !ready else { return }
            ready = true
            price = draft.price?.typed ?? ""
            link = draft.link ?? ""
            stage = w.book.stage(draft)
            order = draft.order ?? orders.first?.id
        }
    }
    private func save() {
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        draft.reference = draft.reference.trimmingCharacters(in: .whitespaces)
        draft.price = price.isEmpty ? nil : ServiceInput.cost(price)
        draft.link = webAddress(link)?.absoluteString
        let value = draft, new = stage == .ordered && order == nil ? OrderFields.value(fresh, shipping: shipping) : nil
        guard w.edit({ book in
            if value.fitted != nil {
                book.articles.firstIndex { $0.id == value.id }.map { book.articles[$0] = value }
                return
            }
            if let new { book.orders.append(new) }
            let standing: RepairBook.Standing = switch stage {
            case .ordered: (new?.id ?? order).map(RepairBook.Standing.ordered) ?? .toOrder
            case .received, .fitted: .received
            case .toOrder: .toOrder
            }
            book.put(value, standing)
        }) else { return }
        if stage != .toOrder { w.basket.remove(value.id) }
        done(value)
        dismiss()
    }
}

struct OrderPage: View {
    @Bindable var w: Workshop
    let id: UUID?
    @State private var draft = Order()
    @State private var shipping = ""
    @State private var original: Order?
    @State private var editing: Article?
    @State private var cancel = false
    private var value: Order? { OrderFields.value(draft, shipping: shipping) }
    var body: some View {
        let wanted = w.articles(.toOrder)
        let list = id == nil ? wanted.filter { w.basket.contains($0.id) } : w.book.articles(in: draft.id)
        Page {
            Section("Pièces") {
                VStack(spacing: 2) {
                    ForEach(id == nil ? wanted : list) { item in
                        HStack(spacing: 0) {
                            if id == nil { Tick("Commander \(item.name)", w.basket.contains(item.id)) { w.basket.formSymmetricDifference([item.id]) } }
                            else if item.fitted == nil {
                                Tick("\(item.name) reçu", item.received != nil, tint: Theme.green) { w.edit { $0.put(item, item.received == nil ? .received : .ordered(draft.id)) } }
                            }
                            ArticleRow(w: w, item: item, named: true, staged: id != nil) { editing = item }
                        }
                    }
                }.padding(.horizontal, -12)
                Button("Ajouter une pièce", systemImage: "plus") { var part = Article(); part.order = id; editing = part }.buttonStyle(PlateButton())
                if !list.isEmpty {
                    HStack {
                        Text("Total").font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text((list.compactMap(\.total).reduce(0, +) + (value?.shipping ?? 0)).euros).font(.figure(22))
                    }
                    if list.contains(where: { $0.price == nil }) { Text("Clique une pièce pour noter son prix.").font(.system(size: 13)).foregroundStyle(Theme.steel) }
                }
            }
            Section("Commande") {
                OrderFields(w: w, order: $draft, shipping: $shipping)
                TrackButton(order: draft)
            }
        } footer: {
            if let id {
                Button("Annuler la commande") { cancel = true }.buttonStyle(PlateButton()).disabled(list.contains { $0.fitted != nil })
                if value != original { Button("Enregistrer") { save() }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("s").disabled(value == nil) }
                else if list.contains(where: { $0.received == nil }) { Button("Tout est arrivé") { w.edit { $0.receive(order: id) }; w.say("Pièces reçues") }.buttonStyle(PlateButton(.main, wide: true)) }
            } else {
                Button("Enregistrer la commande") { save() }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("s").disabled(list.isEmpty || value == nil)
            }
        }
        .onAppear {
            guard original == nil else { return }
            if let id, let found = w.book.orders.first(where: { $0.id == id }) {
                draft = found
                shipping = found.shipping?.typed ?? ""
            }
            original = draft
        }
        .sheet(item: $editing) { item in ArticleSheet(w: w, draft: item, plain: id == nil) { if id == nil { w.basket.insert($0.id) } } }
        // Its last part moved elsewhere: the order no longer exists.
        .onChange(of: list.isEmpty) { _, empty in if id != nil, empty, w.place == .order(id) { w.back() } }
        .confirmationDialog("Annuler cette commande ?", isPresented: $cancel) {
            Button("Annuler la commande", role: .destructive) { if let id { w.back(); w.edit { $0.cancel(order: id) } } }
        } message: { Text("Ses pièces redeviennent à commander.") }
    }
    private func save() {
        guard let order = value else { return }
        let parts = w.articles(.toOrder).filter { w.basket.contains($0.id) }
        guard w.edit({ book in
            if let index = book.orders.firstIndex(where: { $0.id == order.id }) { book.orders[index] = order } else {
                book.orders.append(order)
                for part in parts { book.put(part, .ordered(order.id)) }
            }
        }) else { return }
        draft = order
        original = order
        if id == nil { w.basket = []; w.path = [.repairs, .articles, .order(order.id)] }
        w.say("Commande enregistrée")
    }
}
