// The Claude Code side: each hook runs `notch-yet hook`, which notes what happened and quits.
// Only a permission request stays, blocked, until you answer in the notch or in the terminal.

import Foundation

func runHook() -> Never {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard let e = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let event = e["hook_event_name"] as? String,
          let session = e["session_id"] as? String, !session.isEmpty else { exit(0) }

    let ts = procInfo(getpid())?.start ?? Date().timeIntervalSince1970
    let pid = claudePid()
    let agent = e["agent_id"] as? String
    let project = ((e["cwd"] as? String ?? "") as NSString).lastPathComponent
    let tool = e["tool_name"] as? String ?? ""
    let input = e["tool_input"] as? [String: Any] ?? [:]

    func working(_ pose: Pose, newTurn: Bool = false) {
        guard !isOff("NOTCH_YET_WORKING") else {
            if newTurn { Store.update(session, ts: ts) { _ in nil } }
            return
        }
        Store.update(session, ts: ts) { old in
            // Background subagents go on after Claude is done: they don't bring the notch back.
            if agent != nil, old?.state != .working { return old }
            if !newTurn, old?.state == .done { return old }
            return Session(id: session, claudePid: pid, state: .working, pose: pose, subtitle: project,
                           turnStart: newTurn ? ts : old?.turnStart ?? ts, ts: ts)
        }
    }
    func notice(_ state: Session.State, _ title: String, _ parts: [String]) {
        Store.update(session, ts: ts) { old in
            Session(id: session, claudePid: pid, state: state, title: title,
                    subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                    turnStart: old?.turnStart ?? ts, ts: ts)
        }
    }
    /// Permissions already settled somewhere else (you answered in the terminal, or pressed Esc).
    func dropAsks(where match: (Ask) -> Bool) {
        for a in Store.asks where a.session == session && match(a) { Store.remove("a-\(a.id).json") }
    }

    switch event {
    case "UserPromptSubmit":
        dropAsks { $0.agent == nil }
        working(.think, newTurn: true)
    case "PreToolUse":
        working(pose(for: tool, input))
    case "PostToolUse", "PostToolUseFailure":
        let f = fingerprint(tool, input)
        dropAsks { $0.agent == agent && $0.fingerprint == f }
        working(.think)
    case "PermissionRequest":
        permission(e, session: session, agent: agent, project: project, tool: tool, input: input, notice: notice)
    case "Notification":
        // The notch is already asking about it.
        if Store.asks.contains(where: { $0.session == session }) { exit(0) }
        notice(.need, L("Claude needs you", "Claude te necesita"), [project, translate(e["message"] as? String ?? "")])
    case "Stop":
        dropAsks { $0.agent == nil }
        notice(.done, L("Claude is done", "Claude ha terminado"), [project])
    case "StopFailure":
        dropAsks { $0.agent == nil }
        notice(.need, L("Claude stopped", "Claude se ha parado"), [project, L("API error", "Error de la API")])
    case "SubagentStop":
        dropAsks { $0.agent != nil && $0.agent == agent }
    case "Interrupt":
        dropAsks { $0.agent == nil }
        Store.update(session, ts: ts) { _ in nil }
    case "SessionEnd":
        dropAsks { _ in true }
        // A finished `claude -p` ends right after its Stop: leave that notice up.
        Store.update(session, ts: ts) { old in
            guard var s = old, s.state == .done else { return nil }
            s.claudePid = 0
            return s
        }
    default: break
    }
    startUIIfNeeded()
    exit(0)
}

// MARK: - Permissions

func permission(_ e: [String: Any], session: String, agent: String?, project: String, tool: String,
                input: [String: Any], notice: (Session.State, String, [String]) -> Void) {
    // Nobody is watching a `claude -p` run: don't leave it waiting for a click.
    let unattended = (env["CLAUDE_CODE_ENTRYPOINT"] ?? "").hasPrefix("sdk") || e["permission_mode"] as? String == "dontAsk"
    if unattended || isOff("NOTCH_YET_ASK") { exit(0) }
    // These need an answer, not a yes or a no: that's the terminal's job.
    if tool == "AskUserQuestion" { return notice(.need, L("Claude has a question", "Claude tiene una pregunta"), [project]) }
    if tool == "ExitPlanMode" { return notice(.need, L("Claude has a plan", "Claude tiene un plan"), [project, L("Waiting for your OK", "Esperando tu visto bueno")]) }

    let ask = Ask(id: UUID().uuidString, session: session, agent: agent, hookPid: getpid(), project: project, tool: tool,
                  summary: visible(input["description"] as? String ?? "").replacingOccurrences(of: "\n", with: " "),
                  detail: visible(detail(tool, input)), fingerprint: fingerprint(tool, input),
                  created: Date().timeIntervalSince1970)
    let file = "a-\(ask.id).json", reply = "r-\(ask.id)"
    Store.write(ask, file)
    startUIIfNeeded()

    let claude = claudePid(), deadline = Date().addingTimeInterval(maxLifetime)
    while true {
        let open = access(Store.path(file), F_OK) == 0   // checked before the reply: the notch writes the reply first
        if let d = try? String(contentsOfFile: Store.path(reply), encoding: .utf8) {
            Store.remove(reply)
            var decision: [String: Any] = ["behavior": d == "allow" ? "allow" : "deny"]
            if d != "allow" {
                decision["message"] = "The user denied this. Don't work around it: ask them what to do instead."
            }
            let out = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
            FileHandle.standardOutput.write(try! JSONSerialization.data(withJSONObject: out))
            exit(0)
        }
        // No decision: the question stays in the terminal.
        if !open || Date() > deadline || (claude > 0 && !isAlive(claude)) { Store.remove(file); exit(0) }
        usleep(50_000)
    }
}

func fingerprint(_ tool: String, _ input: [String: Any]) -> String {
    let json = (try? JSONSerialization.data(withJSONObject: input, options: .sortedKeys)) ?? Data()
    var h: UInt64 = 0xcbf29ce484222325   // FNV-1a: Swift's own hash changes on every run
    for b in Array(tool.utf8) + Array(json) { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(h, radix: 16)
}

/// What you're saying yes to, whole.
func detail(_ tool: String, _ input: [String: Any]) -> String {
    func s(_ k: String) -> String? { input[k] as? String }
    if let c = s("command") { return c }
    if let path = s("file_path") ?? s("notebook_path") {
        let home = NSHomeDirectory() + "/"
        var out = path.hasPrefix(home) ? "~/" + path.dropFirst(home.count) : path
        func lines(_ t: String, _ mark: String) { for l in t.components(separatedBy: "\n") { out += "\n\(mark) \(l)" } }
        if let old = s("old_string"), !old.isEmpty { lines(old, "-") }
        if let new = s("new_string") ?? s("content") ?? s("new_source") { lines(new, "+") }
        return out
    }
    if input.count == 1, let only = input.values.first as? String { return only }
    let json = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return json.map { String(decoding: $0, as: UTF8.self) } ?? ""
}

/// Shows characters that could disguise a command (escapes, right-to-left marks, zero-width…).
func visible(_ s: String) -> String {
    var out = ""
    for u in s.unicodeScalars {
        switch u.properties.generalCategory {
        case .control where u != "\n" && u != "\t", .format, .lineSeparator, .paragraphSeparator:
            out += "<U+\(String(u.value, radix: 16, uppercase: true))>"
        default: out.unicodeScalars.append(u)
        }
    }
    return out
}

// MARK: - What Clawd does with each tool

func pose(for tool: String, _ input: [String: Any]) -> Pose {
    switch tool {
    case "Read", "LSP", "ReadMcpResourceTool", "Skill": return .read
    case "Grep", "Glob", "WebSearch", "WebFetch", "ToolSearch": return .search
    case "Bash":
        // The first command that isn't just moving around says what it's about.
        let parts = (input["command"] as? String ?? "").components(separatedBy: CharacterSet(charactersIn: "\n;&|"))
        for p in parts {
            guard let word = p.split(separator: " ").first.map(String.init), !["cd", "export", "set"].contains(word),
                  !word.contains("=") else { continue }
            if ["grep", "rg", "find", "fd", "ls", "curl", "mdfind", "which"].contains(word) { return .search }
            if ["cat", "head", "tail", "sed", "less", "wc", "jq", "bat"].contains(word) { return .read }
            return .type
        }
        return .type
    default: return .type
    }
}
