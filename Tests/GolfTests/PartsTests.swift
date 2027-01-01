import Foundation
import GolfCore
import Testing

@Test func zonesAreFoundByTheNameOfAPart() {
    #expect(Zone.search("colonne").first == .steering && Zone.search("Comodo") == [.steering])
    #expect(Zone.search("pedale").first == .pedals && Zone.search("combiné").first == .cluster)
    #expect(Set(Zone.search("pneus")) == [.frontLeft, .frontRight, .rearLeft, .rearRight])
    #expect(Zone.search("roue avant g") == [.frontLeft])
    #expect(Zone.search("").count == Zone.allCases.count - 1 && Zone.search("zzz").isEmpty)
    // Every zone can be reached, once.
    #expect(Set(Zone.choices).count == Zone.choices.count && Set(Zone.choices) == Set(Zone.allCases).subtracting([.comfort]))
}

@Test func theNameOfAPartHintsAtItsPlaceOnlyWhenItIsClear() {
    #expect(Zone.guess("Colonne de direction") == .steering)
    #expect(Zone.guess("Capteur température extérieure") == .bumperFront)
    #expect(Zone.guess("Batterie HS") == .battery)
    // Four wheels carry a disc, nothing says which one.
    #expect(Zone.guess("Disque de frein") == nil && Zone.guess("") == nil && Zone.guess("Bruit") == nil)
}

@Test func aPartMovesFreelyBetweenItsStages() throws {
    var book = RepairBook()
    let first = Order(supplier: "A"), second = Order(supplier: "B")
    book.orders = [first, second]
    let column = Article(name: "Colonne"), sensor = Article(name: "Sonde")
    book.put(column, .ordered(first.id))
    book.put(sensor, .ordered(first.id))
    #expect(book.stage(book.articles[0]) == .ordered && book.articles(in: first.id).count == 2)
    book.put(book.articles[0], .ordered(second.id))
    book.put(book.articles[1], .toOrder)
    // The first order lost its last part, it goes away.
    #expect(book.orders.map(\.supplier) == ["B"] && book.stage(book.articles[1]) == .toOrder)
    book.put(book.articles[0], .received, on: .distantPast)
    book.put(book.articles[0], .received)
    #expect(book.articles[0].received == .distantPast && book.articles[0].order == second.id)
    book.remove(article: column.id)
    #expect(book.orders.isEmpty && book.articles.count == 1)
    try book.check()
}

@Test func linksAreCompletedAndParcelsFollowed() {
    #expect(webAddress("www.oscaro.com/piece?id=2")?.absoluteString == "https://www.oscaro.com/piece?id=2")
    #expect(webAddress("https://ebay.fr/itm/1") != nil)
    for bad in ["", "colonne", "javascript:alert(1)", "file:///etc/passwd", "deux mots.fr", "ftp://a.fr"] { #expect(webAddress(bad) == nil) }
    #expect(Order(tracking: "6A12345678901").parcel?.host() == "www.laposte.fr")
    #expect(Order(tracking: "1Z999AA10123456784").parcel?.host() == "www.ups.com")
    #expect(Order(tracking: "https://track.fr/1").parcel?.host() == "track.fr")
    #expect(Order(tracking: "XY123").parcel == nil && Order().parcel == nil)
}

@Test func booksOfEarlierVersionsStillOpen() throws {
    let old = #"{"repairs":[],"orders":[],"articles":[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"Durite","reference":"","quantity":1}]}"#
    #expect(try JSONDecoder().decode(RepairBook.self, from: Data(old.utf8)).articles[0].link == nil)
}
