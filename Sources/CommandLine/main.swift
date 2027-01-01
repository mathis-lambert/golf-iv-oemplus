import Agent
import Foundation

/// Speaks to the app that is open. Holds no data and no rule of its own.
var words = Array(CommandLine.arguments.dropFirst())
/// After "--", words belong to the command.
@MainActor func take(_ flag: String) -> Bool {
    guard let index = words.prefix(while: { $0 != "--" }).firstIndex(of: flag) else { return false }
    words.remove(at: index)
    return true
}
let terminal = isatty(STDOUT_FILENO) == 1
let compact = take("--compact"), pretty = take("--pretty") || terminal && !compact, launch = !take("--no-launch")
let help = take("--help") || take("-h")

@MainActor func fail(_ refusal: Refusal) -> Never {
    FileHandle.standardError.write(Data((refusal.json.written(pretty: pretty) + "\n").utf8))
    exit(refusal.kind.exit)
}

/// App that carries this command, through the link in the path of the shell.
let bundle: URL? = {
    let file = URL(filePath: CommandLine.arguments[0]).lastPathComponent == CommandLine.arguments[0] ? Bundle.main.executableURL : URL(filePath: CommandLine.arguments[0])
    let app = file?.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return app?.pathExtension == "app" ? app : nil
}()

switch words.first {
case nil, "help", "--help", "-h":
    if words.count > 1 {
        guard let (command, _) = Parser.command(Array(words.dropFirst())) else {
            let near = Command.all.filter { $0.name.hasPrefix(words[1]) }
            if near.isEmpty { fail(Refusal(.missing, "« \(words.dropFirst().joined(separator: " ")) » n’est pas une commande.", hint: "golfiv help")) }
            print(near.map(Help.page).joined(separator: "\n"))
            exit(0)
        }
        print(Help.page(command))
    } else { print(Help.overview) }
case "guide": print(Help.guide)
case "commands": print(words.contains("--markdown") ? Help.markdown : JSON.array(Command.all.map(\.described)).written(pretty: pretty))
case "version", "--version": print(bundle.flatMap(Bundle.init(url:))?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "développement")
default:
    if help {
        guard let (command, _) = Parser.command(words) else { print(Help.overview); exit(0) }
        print(Help.page(command))
        exit(0)
    }
    do {
        let call = try Parser.parse(words) { String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) }
        var values = call.values
        // The app does not know the folder of the shell.
        if let file = values["file"]?.first { values["file"] = [URL(filePath: (file as NSString).expandingTildeInPath).path] }
        let request = Request(call.command, values)
        let result: (exit: Int32, answer: String)
        do { result = try Wire.call(request) } catch {
            guard error.message == Wire.closedMessage, launch, let bundle, ProcessInfo.processInfo.environment["GOLFIV_DATA"] == nil else { throw error }
            let opener = Process()
            opener.executableURL = URL(filePath: "/usr/bin/open")
            opener.arguments = ["-g", bundle.path]
            try? opener.run()
            opener.waitUntilExit()
            // Only an app that was not there is waited for: a call already sent is never sent twice.
            let end = Date().addingTimeInterval(25)
            while !Wire.answers, Date() < end { usleep(200_000) }
            guard Wire.answers else { throw Refusal(.unreachable, "Golf IV ne répond pas.", hint: "Si une version plus ancienne est ouverte, quitte-la. Sinon ouvre Golf IV et vérifie Réglages, Agents et terminal.") }
            result = try Wire.call(request)
        }
        let text = pretty ? JSON.reindent(result.answer) : result.answer
        (result.exit == 0 ? FileHandle.standardOutput : .standardError).write(Data((text + "\n").utf8))
        exit(result.exit)
    } catch let refusal as Refusal { fail(refusal) }
}
