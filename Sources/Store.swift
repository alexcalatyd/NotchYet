// What the hooks and the notch share: small JSON files in the user's private temp folder.
//   s-<session>.json   what each Claude Code session is doing
//   a-<id>.json        a permission waiting for an answer (its hook is blocked until r-<id> exists)
//   r-<id>             the answer, "allow" or "deny"
//   ui.lock            held by the notch while it's on screen, so there's only ever one

import Foundation

enum Pose: String, Codable { case think, type, read, search, wave, hop }

struct Session: Codable, Equatable {
    enum State: String, Codable { case working, done, need }
    var id: String
    var claudePid: pid_t        // 0 when it wasn't Claude Code who called (scripts)
    var state: State
    var pose: Pose = .think
    var title = ""
    var subtitle = ""
    var turnStart: Double
    var ts: Double              // when the hook that wrote this started
}

struct Ask: Codable, Equatable {
    var id: String
    var session: String
    var agent: String?
    var hookPid: pid_t
    var project: String
    var tool: String
    var summary: String         // Claude's own description, if any
    var detail: String          // exactly what would run
    var fingerprint: String
    var created: Double
}

enum Store {
    static let dir: String = {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        let n = confstr(_CS_DARWIN_USER_TEMP_DIR, &buf, buf.count)
        let base = n > 0 ? String(cString: buf) : NSTemporaryDirectory()
        let d = (base as NSString).appendingPathComponent("notch-yet")
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return d
    }()

    static func path(_ name: String) -> String { dir + "/" + name }
    static func safe(_ id: String) -> String {
        String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" }.map(Character.init).prefix(80))
    }

    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        FileManager.default.contents(atPath: path(name)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    static func write<T: Encodable>(_ value: T, _ name: String) {
        try? JSONEncoder().encode(value).write(to: URL(fileURLWithPath: path(name)), options: .atomic)
    }
    static func remove(_ name: String) { unlink(path(name)) }

    static func all<T: Decodable>(_ type: T.Type, prefix: String) -> [T] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        return names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }.compactMap { read(type, $0) }
    }
    static var sessions: [Session] { all(Session.self, prefix: "s-") }
    static var asks: [Ask] { all(Ask.self, prefix: "a-").sorted { $0.created < $1.created } }

    /// Changes whenever a file is added, replaced or removed.
    static func stamp() -> timespec {
        var st = stat()
        stat(dir, &st)
        return st.st_mtimespec
    }

    static func openLock(_ name: String) -> Int32 { open(path(name), O_CREAT | O_RDWR | O_CLOEXEC, 0o600) }

    static func locked<T>(_ body: () -> T) -> T {
        let fd = openLock("state.lock")
        flock(fd, LOCK_EX)
        defer { close(fd) }
        return body()
    }

    /// Read-modify-write of one session. Async hooks can finish out of order, so a hook that
    /// started before the last one written is ignored. Returning nil removes the session.
    static func update(_ id: String, ts: Double, _ change: (Session?) -> Session?) {
        let name = "s-\(safe(id)).json"
        locked {
            let old = read(Session.self, name)
            if let old = old, old.ts > ts { return }
            if let new = change(old) { if new != old { write(new, name) } } else if old != nil { remove(name) }
        }
    }

    /// Removes a session only if nobody has written to it since we read it.
    static func forget(_ s: Session) {
        let name = "s-\(safe(s.id)).json"
        locked { if read(Session.self, name)?.ts == s.ts { remove(name) } }
    }

    static func answer(_ a: Ask, _ decision: String) {
        try? decision.write(toFile: path("r-\(a.id)"), atomically: true, encoding: .utf8)   // before removing the ask
        remove("a-\(a.id).json")
    }
}

// MARK: - Processes

func procInfo(_ pid: pid_t) -> (parent: pid_t, name: String, start: Double)? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
    let name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    let t = info.kp_proc.p_starttime
    return (info.kp_eproc.e_ppid, name, Double(t.tv_sec) + Double(t.tv_usec) / 1e6)
}

/// The process that ran the hook, past any shell in between.
func claudePid() -> pid_t {
    var pid = getppid()
    while pid > 1, let p = procInfo(pid), ["sh", "bash", "zsh", "dash", "env"].contains(p.name) { pid = p.parent }
    return pid > 1 ? pid : 0
}

func isAlive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 || errno == EPERM }
