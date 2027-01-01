import Foundation
import Testing
@testable import Agent

private func parse(_ words: String...) throws -> Parser.Call { try Parser.parse(words) }
private func refusal(_ words: String...) -> Refusal? { do { _ = try Parser.parse(words); return nil } catch { return error } }

@Test func theCatalogueIsSound() {
    #expect(Set(Command.all.map(\.name)).count == Command.all.count)
    #expect(Command.families.flatMap { Command.family($0.names) }.count == Command.all.count)
    for command in Command.all {
        #expect(Set(command.parameters.map(\.name)).count == command.parameters.count, "\(command.name)")
        // A repeated word swallows the rest, an optional one never precedes a needed one.
        #expect(command.positional.dropLast().allSatisfy { !$0.repeats }, "\(command.name)")
        #expect(zip(command.positional, command.positional.dropFirst()).allSatisfy { $0.required || !$1.required }, "\(command.name)")
        #expect(!command.parameters.contains { ["json", "pretty", "compact", "help", "no-launch"].contains($0.name) })
        #expect(command.summary.hasSuffix(".") && command.parameters.allSatisfy { $0.summary.hasSuffix(".") }, "\(command.name)")
    }
}

/// The examples are what an agent copies first.
@Test func everyExampleIsAccepted() throws {
    for command in Command.all where !command.parameters.contains(where: \.required) || command.example.count > command.name.count + 7 {
        var words = [String](), quoted = false, word = ""
        for letter in command.example.dropFirst(7) {
            if letter == "\"" { quoted.toggle() } else if letter == " ", !quoted { words.append(word); word = "" } else { word.append(letter) }
        }
        words.append(word)
        #expect(try Parser.parse(words).command == command.name)
    }
}

@Test func wordsBecomeACall() throws {
    #expect(try parse("part", "add", "--name", "Durite", "--price=12,5", "--stage", "to-order").values == ["name": ["Durite"], "price": ["12,5"], "stage": ["to-order"]])
    #expect(try parse("unit", "measure", "engine", "3", "11", "--samples", "2").values == ["unit": ["engine"], "group": ["3", "11"], "samples": ["2"]])
    #expect(try parse("scan", "--all").values == ["all": ["on"]])
    #expect(try parse("repair", "step", "ab", "--", "--done").values["text"] == ["--done"])
    #expect(try parse("checkup").command == "checkup" && parse("checkup", "clear").command == "checkup clear")
    let call = try Parser.parse(["repair", "add", "--json", "-"]) { #"{"title":"L’aiguille\nvibre","planned":"2027-01-09"}"# }
    #expect(call.values == ["title": ["L’aiguille\nvibre"], "planned": ["2027-01-09"]])
    #expect(try Parser.parse(["order", "add", "--json", #"{"part":["a","b"],"shipping":6.9}"#]).values == ["part": ["a", "b"], "shipping": ["6.9"]])
}

@Test func mistakesAreExplained() {
    #expect(refusal("fly")?.kind == .usage)
    #expect(refusal("repair")?.message.contains("repair add") == true)
    #expect(refusal("repair", "add")?.message.contains("title") == true)
    #expect(refusal("repair", "add", "--title", "")?.kind == .usage)
    #expect(refusal("part", "add", "--name", "a", "--colour", "red")?.message.contains("--colour") == true)
    #expect(refusal("part", "add", "--name", "a", "--price", "gratuit")?.message.contains("12.50") == true)
    #expect(refusal("part", "add", "--name", "a", "--price", "-3") != nil)
    #expect(refusal("part", "add", "--name", "a", "--date", "2026-02-30") != nil)
    #expect(refusal("part", "add", "--name", "a", "b")?.message.contains("en trop") == true)
    #expect(refusal("part", "add", "--name") != nil)
    #expect(refusal("control", "engine", "on")?.message.contains("lock") == true)
    #expect(refusal("repair", "add", "--json", "[1]") != nil)
    #expect(Set(Refusal.Kind.allCases.map(\.exit)).count == Refusal.Kind.allCases.count && !Refusal.Kind.allCases.contains { $0.exit == 0 })
}

@Test func valuesKeepTheirMeaning() throws {
    let command = Command.all.first { $0.name == "part edit" }!
    let values = try Arguments(["id": ["ab"], "price": ["19,99"], "expected": ["2027-01-09"], "link": [""], "quantity": ["2"]], for: command)
    #expect(values.money("price") == Decimal(string: "19.99") && values.whole("quantity") == 2)
    #expect(values.day("expected").map(Arguments.day) == "2027-01-09")
    #expect(values.has("link") && values.text("link") == nil && !values.has("name"))
    #expect(throws: Refusal.self) { try Arguments(["id": ["a", "b"]], for: command) }
}

@Test func answersKeepTheirOrderAndEscapes() throws {
    let value: JSON = ["b": 1, "a": "« l’eau »\n\"x\"\\", "none": .null, "list": [true, .money(Decimal(string: "21.08"))], "empty": .object([])]
    let text = value.written()
    #expect(text == #"{"b":1,"a":"« l’eau »\n\"x\"\\","list":[true,21.08],"empty":{}}"#)
    #expect(JSON.reindent(text) == value.written(pretty: true))
    #expect(try JSONSerialization.jsonObject(with: Data(text.utf8)) is [String: Any])
}

/// A call blocks its thread, as in the command. Here the app shares the process, so each call gets a thread of its own.
private func call(_ command: String, _ word: String = "", _ path: String) async throws -> (exit: Int32, answer: String) {
    try await withCheckedThrowingContinuation { done in
        Thread.detachNewThread { done.resume(with: Result { try Wire.call(Request(command, ["x": [word]]), path: path) }) }
    }
}
/// Kept short: the address of a socket holds a hundred characters.
private func place() -> String { "/tmp/golfiv-\(UUID().uuidString.prefix(8)).sock" }

@Test func aCallCrossesTheSocketAndComesBack() async throws {
    let path = place()
    let listener = try #require(Listener(path: path) { request in
        request.command == "status" ? .success(["echo": .string(request.arguments["x"]?.first ?? "")]) : .failure(Refusal(.missing, "Rien"))
    })
    defer { listener.stop() }
    let long = String(repeating: "é", count: 200_000)
    let results = try await withThrowingTaskGroup(of: Bool.self) { group in
        for index in 0..<12 {
            group.addTask {
                let word = index == 0 ? long : "n\(index)"
                return try await call("status", word, path) == (0, JSON.object([.init(name: "echo", value: .string(word))]).written())
            }
        }
        return try await group.reduce(into: []) { $0.append($1) }
    }
    #expect(results.count == 12 && results.allSatisfy(\.self))
    #expect(try await call("other", "", path).exit == Refusal.Kind.missing.exit)
    // Only its owner can open it, and a second app does not steal it.
    #expect(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int == 0o600)
    #expect(Listener(path: path) { _ in .success(.null) } == nil)
    listener.stop()
    await #expect(throws: Refusal.self) { try await call("status", "", path) }
    // A file left by an app that was killed does not block the next one.
    let dead = Wire.socket(path, bind)
    close(dead)
    let next = Listener(path: path) { _ in .success(.null) }
    #expect(next != nil)
    next?.stop()
}

@Test func aCallerThatLeavesCancelsItsQuestion() async throws {
    let path = place()
    let (stream, told) = AsyncStream.makeStream(of: Bool.self)
    let listener = try #require(Listener(path: path) { _ in
        do { try await Task.sleep(for: .seconds(20)); told.yield(false) } catch { told.yield(true) }
        return .success(.null)
    })
    defer { listener.stop() }
    let line = Wire.socket(path, connect)
    #expect(Wire.send(#"{"version":1,"command":"scan","arguments":{}}"#, line))
    try await Task.sleep(for: .milliseconds(200))
    close(line)
    #expect(await stream.first { _ in true } == true)
}
