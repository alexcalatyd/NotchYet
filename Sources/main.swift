// Notch Yet — Clawd lives in the MacBook notch while Claude Code works, tells you when it's done
// and lets you answer its permissions. Nothing stays running once Claude is: a hook starts it,
// and it quits when there's nothing left to show.
//
//   notch-yet hook                 what the Claude Code hooks run (their JSON arrives on stdin)
//   notch-yet done ["Title"]       "Claude is done", or your own title
//   notch-yet need ["Title"]       "Claude needs you", or your own title
//   notch-yet install-hooks        add the hooks to ~/.claude/settings.json (non-plugin installs)
//   notch-yet uninstall-hooks      remove them
//
// Settings (environment variables, e.g. in the "env" block of ~/.claude/settings.json):
//   NOTCH_YET_LANG=en|es        language (default: the system's)
//   NOTCH_YET_SOUND=Glass       play a system sound (any name in /System/Library/Sounds); off by default
//   NOTCH_YET_TIMEOUT=3600      seconds before it hides by itself if you're away
//   NOTCH_YET_WORKING=off       don't show Clawd while Claude works
//   NOTCH_YET_ASK=off           don't answer permissions from the notch

import Foundation

let version = "1.1.0"

enum Mode: String { case done, need }

let env = ProcessInfo.processInfo.environment
let gracePeriod: TimeInterval = 0.8      // input before this doesn't count, so it doesn't vanish instantly
let maxLifetime: TimeInterval = TimeInterval(env["NOTCH_YET_TIMEOUT"] ?? "") ?? 3600

func isOff(_ name: String) -> Bool { ["off", "0", "false", "no"].contains(env[name]?.lowercased() ?? "") }

// MARK: - Language

let spanish: Bool = {
    if let l = env["NOTCH_YET_LANG"]?.lowercased() { return l.hasPrefix("es") }
    return (Locale.preferredLanguages.first ?? "en").hasPrefix("es")
}()

func L(_ en: String, _ es: String) -> String { spanish ? es : en }

func translate(_ msg: String) -> String {
    let prefix = "Claude needs your permission to use "
    if msg.hasPrefix(prefix) { return L("Permission to use ", "Permiso para usar ") + msg.dropFirst(prefix.count) }
    if msg.hasPrefix("Claude is waiting for your input") { return L("Waiting for your answer", "Esperando tu respuesta") }
    return msg
}

// MARK: - By hand (scripts, or hooks from 1.0)

func manual(_ rest0: [String]) -> Never {
    var rest = rest0
    var state = Session.State.done
    if let first = rest.first, first == "done" || first == "need" { state = first == "need" ? .need : .done; rest.removeFirst() }
    let title = rest.isEmpty ? (state == .done ? L("Claude is done", "Claude ha terminado")
                                               : L("Claude needs you", "Claude te necesita"))
                             : rest.joined(separator: " ")
    var parts: [String] = []
    if isatty(STDIN_FILENO) == 0,
       let obj = (try? JSONSerialization.jsonObject(with: FileHandle.standardInput.readDataToEndOfFile())) as? [String: Any] {
        if let cwd = obj["cwd"] as? String, !cwd.isEmpty { parts.append((cwd as NSString).lastPathComponent) }
        if state == .need, let msg = obj["message"] as? String, !msg.isEmpty { parts.append(translate(msg)) }
    }
    let now = Date().timeIntervalSince1970
    let s = Session(id: "manual", claudePid: 0, state: state, title: title, subtitle: parts.joined(separator: " · "), turnStart: now, ts: now)
    Store.update(s.id, ts: now) { _ in s }
    startUIIfNeeded()
    exit(0)
}

// MARK: - Hooks in ~/.claude/settings.json (for installs without the plugin)

let settingsPath = ((env["HOME"] ?? NSHomeDirectory()) as NSString).appendingPathComponent(".claude/settings.json")

func loadSettings() -> [String: Any] {
    guard let data = FileManager.default.contents(atPath: settingsPath), !data.isEmpty else { return [:] }
    guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        fail("\(settingsPath) isn't valid JSON; not touching it.")
    }
    return obj
}

func saveSettings(_ s: [String: Any]) {
    let dir = (settingsPath as NSString).deletingLastPathComponent
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    if FileManager.default.fileExists(atPath: settingsPath) {
        try? FileManager.default.removeItem(atPath: settingsPath + ".bak")
        try? FileManager.default.copyItem(atPath: settingsPath, toPath: settingsPath + ".bak")
    }
    do {
        let data = try JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        // JSONSerialization writes `"key" : value`; tidy it to the usual `"key": value`.
        var text = String(decoding: data, as: UTF8.self)
        text = text.replacingOccurrences(of: #"(?m)^(\s*"(?:[^"\\]|\\.)*") : "#, with: "$1: ", options: .regularExpression)
        try (text + "\n").write(toFile: settingsPath, atomically: true, encoding: .utf8)
    } catch { fail("couldn't write \(settingsPath): \(error)") }
}

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write("notch-yet: \(msg)\n".data(using: .utf8)!)
    exit(1)
}

/// Removes every hook entry whose command mentions notch-yet; drops groups and events left empty.
func stripOurHooks(_ hooks: [String: Any]) -> [String: Any] {
    var out: [String: Any] = [:]
    for (event, value) in hooks {
        guard let groups = value as? [[String: Any]] else { out[event] = value; continue }
        let kept: [[String: Any]] = groups.compactMap { group in
            guard let list = group["hooks"] as? [[String: Any]] else { return group }
            let rest = list.filter { !(($0["command"] as? String) ?? "").contains("notch-yet") }
            if rest.isEmpty { return nil }
            var g = group; g["hooks"] = rest; return g
        }
        if !kept.isEmpty { out[event] = kept }
    }
    return out
}

func installHooks() -> Never {
    let exe = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath().path
    var s = loadSettings()
    var hooks = stripOurHooks(s["hooks"] as? [String: Any] ?? [:])
    func add(_ event: String, _ entry: [String: Any]) {
        hooks[event] = (hooks[event] as? [[String: Any]] ?? []) + [entry]
    }
    // The same ones as hooks/hooks.json.
    for event in ["UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure"] {
        add(event, ["hooks": [["type": "command", "command": "\"\(exe)\" hook", "async": true]]])
    }
    for event in ["Stop", "StopFailure", "SubagentStop", "Interrupt", "SessionEnd"] {
        add(event, ["hooks": [["type": "command", "command": "\"\(exe)\" hook"]]])
    }
    add("PermissionRequest", ["hooks": [["type": "command", "command": "\"\(exe)\" hook", "timeout": 3660]]])
    add("Notification", ["matcher": "permission_prompt|elicitation_dialog",
                         "hooks": [["type": "command", "command": "\"\(exe)\" hook"]]])
    s["hooks"] = hooks
    saveSettings(s)
    print("Hooks added to \(settingsPath) (backup in settings.json.bak). New Claude Code sessions will use them.")
    exit(0)
}

func uninstallHooks() -> Never {
    var s = loadSettings()
    let hooks = stripOurHooks(s["hooks"] as? [String: Any] ?? [:])
    if hooks.isEmpty { s.removeValue(forKey: "hooks") } else { s["hooks"] = hooks }
    saveSettings(s)
    print("Hooks removed from \(settingsPath).")
    exit(0)
}

let usage = """
Notch Yet \(version) — Claude Code in your notch.

  notch-yet hook              what the Claude Code hooks run
  notch-yet done [title]      show "Claude is done"
  notch-yet need [title]      show "Claude needs you"
  notch-yet install-hooks     add the hooks to ~/.claude/settings.json
  notch-yet uninstall-hooks   remove them
  notch-yet --version

Installed as a Claude Code plugin, the hooks come with it: you don't need install-hooks.
"""

// MARK: - Entry point

let argv = CommandLine.arguments
switch argv.count > 1 ? argv[1] : "done" {
case "--ui": runUI()
case "hook": runHook()
case "install-hooks": installHooks()
case "uninstall-hooks": uninstallHooks()
case "-v", "--version": print(version)
case "-h", "--help", "help": print(usage)
default: manual(Array(argv.dropFirst()))
}
