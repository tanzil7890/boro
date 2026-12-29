// MARK: feat/bots
// `Boro --bots-selftest`: checks the rules that keep the notch's key and your password safe (which
// server addresses Boro will talk to), and the reading of what the server says about a task,
// without touching a server. Prints PASS / FAIL lines and exits 0 only when everything passed.

import Foundation

enum BotsSelfTest {
    @MainActor static func run() -> Never {
        var lines: [String] = [], failures = 0
        func check(_ name: String, _ ok: Bool) { lines.append((ok ? "PASS " : "FAIL ") + name); if !ok { failures += 1 } }

        // MARK: Addresses
        func ok(_ s: String) -> Bool { BotsConfig.clean(s) != nil }
        check("this Mac over http is accepted", ok("http://127.0.0.1:5173") && ok("http://localhost:5173") && ok("http://[::1]:5173"))
        check("another machine over https is accepted", ok("https://bots.example.com") && ok("https://bots.example.com:8443"))
        check("a trailing slash and spaces are forgiven", BotsConfig.clean("  https://bots.example.com/ ").map(BotsConfig.origin(of:)) == "https://bots.example.com")
        check("another machine over plain http is refused", !ok("http://bots.example.com") && !ok("http://192.168.1.20:5173"))
        check("a name that only looks like this Mac is refused over http", !ok("http://localhost.example.com") && !ok("http://127.0.0.1.example.com"))
        check("an address with a name and password in it is refused", !ok("https://user:pass@bots.example.com"))
        check("an address with a path, a question or a # is refused", !ok("https://bots.example.com/app") && !ok("https://bots.example.com?x=1") && !ok("https://bots.example.com#x"))
        check("other schemes are refused", !ok("file:///etc/passwd") && !ok("ftp://bots.example.com") && !ok("javascript:alert(1)") && !ok("bots.example.com"))
        check("nothing is refused", !ok("") && !ok("   "))
        check("the usual ports are left out of an origin", BotsConfig.origin(of: URL(string: "https://Bots.Example.com:443/x")!) == "https://bots.example.com"
              && BotsConfig.origin(of: URL(string: "http://127.0.0.1:80")!) == "http://127.0.0.1")
        check("another port is part of an origin", BotsConfig.origin(of: URL(string: "http://127.0.0.1:5173/app")!) == "http://127.0.0.1:5173")

        // MARK: Node.js versions the server runs on
        check("24.24 and later in the 24 line run it", BotsServer.newEnough([24, 24, 0]) && BotsServer.newEnough([24, 30, 2]))
        check("26.15.1 and later run it", BotsServer.newEnough([26, 15, 1]) && BotsServer.newEnough([26, 16, 0]) && BotsServer.newEnough([28, 0, 0]))
        check("older ones, and the 25 line, do not", !BotsServer.newEnough([22, 17, 0]) && !BotsServer.newEnough([24, 23, 9]) && !BotsServer.newEnough([25, 9, 0]) && !BotsServer.newEnough([26, 15, 0]))

        // MARK: What the server says about a task
        func task(_ json: String) -> RemoteTask? { ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]).flatMap(RemoteTask.init) }
        let w = task(#"{"id":"t1","object":"task","bot_id":"b1","status":"working","output":"So far","question":null,"error":null}"#)
        check("a working task is read", w?.id == "t1" && w?.bot == "b1" && w?.status == .working && w?.output == "So far" && w?.question == nil)
        let q = task(#"{"id":"t1","bot_id":"b1","status":"needs_input","output":"","question":"Which one?","error":null}"#)
        check("a question is read", q?.status == .needsInput && q?.question == "Which one?")
        check("an empty question counts as none", task(#"{"id":"t1","status":"needs_input","question":""}"#)?.question == nil)
        check("a failed task carries its reason", task(#"{"id":"t1","status":"failed","error":"The bot could not finish this task"}"#)?.error == "The bot could not finish this task")
        check("a status Boro does not know is not a task", task(#"{"id":"t1","status":"dreaming"}"#) == nil)
        check("an answer without an id is not a task", task(#"{"status":"working"}"#) == nil)

        // MARK: What the server says a bot did or needs
        func alert(_ json: String) -> BotAlert? { ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]).flatMap(BotAlert.init) }
        let help = alert(#"{"object":"alert","kind":"help","title":"Research needs you","body":"Which report?","bot_id":"b1","space_id":"s1","needs_you":true}"#)
        check("a bot waiting on you is read", help?.kind == .help && help?.bot == "b1" && help?.needsYou == true && help?.title == "Research needs you")
        check("a finished turn does not need you", alert(#"{"kind":"completion","title":"Done","body":"","bot_id":"b1","needs_you":false}"#)?.needsYou == false)
        check("news of a kind Boro does not know is dropped", alert(#"{"kind":"gossip","bot_id":"b1"}"#) == nil)
        check("news without its bot is dropped", alert(#"{"kind":"help","title":"x"}"#) == nil)

        // MARK: The window takes the page's colour
        func rgb(_ s: String) -> [Int]? { BotsWindowController.colour(s).map { [Int(round($0.redComponent * 255)), Int(round($0.greenComponent * 255)), Int(round($0.blueComponent * 255))] } }
        check("a hex colour is read", rgb("#0a0a0a") == [10, 10, 10] && rgb("#FFF") == [255, 255, 255])
        check("an rgb() colour is read", rgb("rgb(10, 20, 30)") == [10, 20, 30] && rgb("rgba(250, 250, 250, 1)") == [250, 250, 250])
        check("anything else is not a colour", rgb("") == nil && rgb("red") == nil && rgb("#12") == nil && rgb("rgb(300, 0, 0)") == nil)

        // MARK: What can be handed to a bot
        let file = [TaskAttachment(kind: .file(URL(fileURLWithPath: "/a/b.pdf")), name: "b.pdf")]
        let words = [TaskAttachment(kind: .text("some notes"), name: "notes"), TaskAttachment(kind: .link("https://example.com/a"), name: "example.com")]
        check("a file is not handed to a bot from the notch", BotTasks.refusal(file, text: "Summarise") != nil)
        check("text and links are", BotTasks.refusal(words, text: "Summarise") == nil)
        check("a message too long for the server is refused", BotTasks.refusal([], text: String(repeating: "x", count: 95_000)) != nil)

        // MARK: The card
        var t = BoroTask(prompt: "p", title: "T")
        t.bot = "b1"; t.botName = "Research"; t.remote = "t1"; t.question = "Which one?"
        if let d = try? JSONEncoder().encode(t), let back = try? JSONDecoder().decode(BoroTask.self, from: d) { check("a bot's task survives being saved and loaded", back == t) } else { check("bot task round trip", false) }
        if let old = try? JSONDecoder().decode(BoroTask.self, from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","prompt":"p"}"#.utf8)) {
            check("a task saved before bots existed is this Mac's", old.bot == nil && old.remote == nil && old.question == nil)
        } else { check("old task file", false) }

        print(lines.joined(separator: "\n"))
        print(failures == 0 ? "All \(lines.count) bots checks passed." : "\(failures) of \(lines.count) bots checks FAILED.")
        exit(failures == 0 ? 0 : 1)
    }
}
