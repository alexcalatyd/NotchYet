// The notch itself: one panel over the physical one that changes size with what there is to show,
// and quits when there's nothing left.

import AppKit
import SwiftUI

// MARK: - Notch shape (concave ears on top, rounded corners below)

struct NotchShape: Shape {
    var topR: CGFloat
    var botR: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topR, botR) }
        set { topR = newValue.first; botR = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let br = max(0, min(botR, h / 2, (w - 2 * topR) / 2))
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addQuadCurve(to: CGPoint(x: topR, y: topR), control: CGPoint(x: topR, y: 0))
        p.addLine(to: CGPoint(x: topR, y: h - br))
        p.addQuadCurve(to: CGPoint(x: topR + br, y: h), control: CGPoint(x: topR, y: h))
        p.addLine(to: CGPoint(x: w - topR - br, y: h))
        p.addQuadCurve(to: CGPoint(x: w - topR, y: h - br), control: CGPoint(x: w - topR, y: h))
        p.addLine(to: CGPoint(x: w - topR, y: topR))
        p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - topR, y: 0))
        p.closeSubpath()
        return p
    }
}

// MARK: - What's on screen

enum Scene: Equatable {
    case hidden
    case working(Pose, since: Double)
    case waiting                                  // something needs you, but you've already seen it
    case notice(Session)
    case ask(Ask, pending: Int)

    var isOpen: Bool { switch self { case .notice, .ask: return true; default: return false } }
    var isCompact: Bool { switch self { case .working, .waiting: return true; default: return false } }
    var pose: Pose {
        switch self {
        case .working(let p, _): return p
        case .notice(let s) where s.state == .done: return .hop
        case .hidden: return .hop
        default: return .wave
        }
    }
}

/// Sizes for the screen we're on. Widths include the "ears" on each side.
struct Metrics {
    var notchW: CGFloat = 190, notchH: CGFloat = 0, topInset: CGFloat = 6
    var compactPx: CGFloat = 2.5
    let wing: CGFloat = 54
    let codeFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)

    init(_ screen: NSScreen) {
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            notchW = screen.frame.width - l.width - r.width
            notchH = screen.safeAreaInsets.top
            topInset = notchH
        }
        if screen.backingScaleFactor < 2 { compactPx = 2 }
    }

    var compactH: CGFloat { max(notchH, 30) }
    var openW: CGFloat { max(notchW + 200, 380) }
    var askW: CGFloat { max(notchW + 250, 430) }
    var largest: CGSize { CGSize(width: askW, height: topInset + 60 + Metrics.codeMax + 56) }

    static let codeMax: CGFloat = 150
    func codeHeight(_ text: String) -> CGFloat { min(fullCodeHeight(text), Metrics.codeMax) }
    func fullCodeHeight(_ text: String) -> CGFloat {
        let r = (String(text.prefix(4000)) as NSString).boundingRect(
            with: CGSize(width: askW - 48 - 20 - 4, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: [.font: codeFont])
        return ceil(r.height) + 18
    }

    func size(_ s: Scene) -> CGSize {
        switch s {
        case .hidden: return CGSize(width: notchW + 12, height: max(notchH, 1))
        case .working, .waiting: return CGSize(width: notchW + 12 + 2 * wing, height: compactH)
        case .notice: return CGSize(width: openW, height: topInset + 60)
        case .ask(let a, _): return CGSize(width: askW, height: topInset + 60 + codeHeight(a.detail) + 56)
        }
    }
}

final class Model: ObservableObject {
    @Published var scene = Scene.hidden
    @Published var poseStart = Date()
    @Published var calm = false         // the big hop is over: no need to draw so often
    @Published var armed = false        // the buttons work once you've had time to see them
    var answer: (Ask, String) -> Void = { _, _ in }
    var reopen: () -> Void = {}
}

// MARK: - Views

struct NotchView: View {
    @ObservedObject var model: Model
    let m: Metrics

    var body: some View {
        let scene = model.scene, size = m.size(scene), open = scene.isOpen
        let px = open ? 4 : m.compactPx
        ZStack(alignment: .topLeading) {
            content(scene)
            Clawd(pose: scene.pose, px: px, fps: open && !model.calm ? 30 : 8, start: model.poseStart)
                .offset(x: open ? 24 : 6 + (m.wing - 16 * px) / 2 + 3,
                        y: open ? m.topInset + 6 : (m.compactH - 10 * px) / 2)
                .opacity(scene == .hidden ? 0 : 1)
                .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(shape(scene))
        // soft black halo: hides the edge between the LCD's black and the physical notch
        .background(
            shape(scene)
                .fill(Color.black)
                .shadow(color: .black.opacity(open ? 0.85 : 0), radius: 6)
                .shadow(color: .black.opacity(open ? 0.6 : 0), radius: 18, y: 4)
        )
        .contentShape(Rectangle())
        .onTapGesture { if scene == .waiting { model.reopen() } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func shape(_ s: Scene) -> NotchShape { NotchShape(topR: s.isOpen ? 12 : 6, botR: s.isOpen ? 24 : 10) }

    @ViewBuilder private func content(_ scene: Scene) -> some View {
        let size = m.size(scene)
        switch scene {
        case .hidden: EmptyView()
        case .working(_, let since):
            Elapsed(since: since)
                .frame(width: m.wing, height: m.compactH)
                .offset(x: size.width - m.wing - 9)
                .transition(.opacity)
        case .waiting:
            Circle().fill(clawdOrange).frame(width: 7, height: 7)
                .frame(width: m.wing, height: m.compactH)
                .offset(x: size.width - m.wing - 6)
                .transition(.opacity)
        case .notice(let s):
            Heading(title: s.title, subtitle: s.subtitle, hot: s.state == .need)
                .padding(.leading, 100).padding(.trailing, 24).padding(.top, m.topInset + 10)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .transition(.opacity)
        case .ask(let a, let pending):
            AskView(ask: a, pending: pending, m: m, armed: model.armed) { model.answer(a, $0) }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .id(a.id)
                .transition(.opacity)
        }
    }
}

struct Heading: View {
    let title: String, subtitle: String, hot: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(hot ? clawdOrange : Color.white.opacity(0.72))
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }
}

struct Elapsed: View {
    let since: Double
    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSince1970: since), by: 1)) { ctx in
            let s = max(0, Int(ctx.date.timeIntervalSince1970 - since + 0.05))
            Text(s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%dh%02d", s / 3600, s / 60 % 60))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundColor(.white.opacity(0.6))
        }
    }
}

struct AskView: View {
    let ask: Ask, pending: Int, m: Metrics, armed: Bool
    let answer: (String) -> Void

    private var toolName: String {
        guard ask.tool.hasPrefix("mcp__") else { return ask.tool }
        return ask.tool.dropFirst(5).replacingOccurrences(of: "__", with: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading(title: L("Claude wants to use ", "Claude quiere usar ") + toolName,
                    subtitle: [ask.project, ask.summary].filter { !$0.isEmpty }.joined(separator: " · "), hot: true)
                .padding(.leading, 76)
                .frame(height: 50, alignment: .center)
            ScrollView(.vertical) {
                Text(ask.detail)
                    .font(Font(m.codeFont))
                    .foregroundColor(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 9)
            }
            .frame(height: m.codeHeight(ask.detail))
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.10)))
            .padding(.top, 6)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    if m.fullCodeHeight(ask.detail) > Metrics.codeMax {
                        Text(L("↓ Scroll to see it all", "↓ Desliza para verlo todo")).foregroundColor(clawdOrange)
                    }
                    if pending > 1 {
                        Text(L("\(pending - 1) more waiting", pending == 2 ? "Falta 1 más" : "Faltan \(pending - 1) más"))
                            .foregroundColor(.white.opacity(0.55))
                    }
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                Spacer(minLength: 0)
                Button(L("Deny", "Denegar")) { answer("deny") }.buttonStyle(Pill(main: false))
                Button(L("Allow", "Permitir")) { answer("allow") }.buttonStyle(Pill(main: true))
            }
            .padding(.top, 10)
            .disabled(!armed)
            .opacity(armed ? 1 : 0.45)
        }
        .padding(.horizontal, 24)
        .padding(.top, m.topInset + 2)
    }
}

struct Pill: ButtonStyle {
    let main: Bool
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .foregroundColor(main ? .black : .white)
            .frame(minWidth: 74)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(main ? clawdOrange : Color.white.opacity(0.17)))
            .contentShape(Capsule())
            .scaleEffect(c.isPressed ? 0.95 : 1)
            .opacity(c.isPressed ? 0.8 : 1)
    }
}

/// The panel never becomes the active window, so the first click has to count.
final class ClickableHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Controller

final class Controller {
    private let lock: Int32
    private let panel: NSPanel
    private let model = Model()
    private let m: Metrics
    private let screen: NSScreen

    private var sessions: [Session] = [], asks: [Ask] = []
    private var stamp = timespec(), lastSweep = Date.distantPast
    private var seen: [String: Double] = [:]      // sessions whose "needs you" you've already seen
    private var tucked: Set<String> = []          // permissions you've gone to answer in the terminal
    private var hostApps: [String: pid_t] = [:]
    private var shownAt = Date(), poseAt = Date.distantPast
    private var closingAt: Date?

    init(lock: Int32) {
        self.lock = lock
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        m = Metrics(screen)
        let pad: CGFloat = 48   // room for the spring's overshoot and the halo
        let rect = NSRect(x: screen.frame.midX - m.largest.width / 2 - pad, y: screen.frame.maxY - m.largest.height - pad,
                          width: m.largest.width + 2 * pad, height: m.largest.height + pad)
        panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = ClickableHost(rootView: NotchView(model: model, m: m))
        panel.setFrame(rect, display: true)
        panel.orderFrontRegardless()

        model.answer = { [weak self] ask, decision in
            guard let self = self, self.model.armed else { return }
            Store.answer(ask, decision)
            self.tick()
        }
        model.reopen = { [weak self] in self?.tucked = []; self?.tick() }
    }

    func start() {
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func reload() {
        let now = Store.stamp()
        let sweep = Date().timeIntervalSince(lastSweep) > 1
        guard sweep || now.tv_sec != stamp.tv_sec || now.tv_nsec != stamp.tv_nsec else { return }
        stamp = now
        sessions = Store.sessions.sorted { $0.ts > $1.ts }
        asks = Store.asks
        guard sweep else { return }
        lastSweep = Date()
        // Whoever closed the terminal or killed Claude won't be sending any more hooks.
        for s in sessions where s.claudePid > 0 && !isAlive(s.claudePid) { Store.forget(s) }
        for a in asks where !isAlive(a.hookPid) { Store.remove("a-\(a.id).json") }
        let old = Date().timeIntervalSince1970 - maxLifetime
        for s in sessions where s.ts < old { Store.forget(s) }
    }

    private func wanted() -> Scene {
        if let a = asks.first(where: { !tucked.contains($0.id) }) { return .ask(a, pending: asks.count) }
        if let s = sessions.first(where: { $0.state != .working && seen[$0.id] != $0.ts }) {
            guard s.state == .done else { return .notice(s) }
            // Everyone who has finished, in one go.
            var all = s, names: [String] = []
            for d in sessions where d.state == .done && d.title == s.title && !d.subtitle.isEmpty && !names.contains(d.subtitle) {
                names.append(d.subtitle)
            }
            all.subtitle = names.joined(separator: " · ")
            return .notice(all)
        }
        if !asks.isEmpty || sessions.contains(where: { $0.state == .need }) { return .waiting }
        if let s = sessions.first(where: { $0.state == .working }) { return .working(s.pose, since: s.turnStart) }
        return .hidden
    }

    private func tick() {
        reload()
        if model.scene.isOpen { handleInput() }
        show(wanted())

        let since = Date().timeIntervalSince(shownAt)
        if case .ask = model.scene, !model.armed, since > 0.7 { withAnimation(.easeOut(duration: 0.15)) { model.armed = true } }

        if !model.calm, since > 2.5 { model.calm = true }

        // Clicks only land on the black part, and only when there's something to click.
        var clickable = false
        switch model.scene {
        case .ask, .waiting:
            let s = m.size(model.scene), p = NSEvent.mouseLocation
            clickable = abs(p.x - screen.frame.midX) < s.width / 2 && p.y > screen.frame.maxY - s.height
            if model.scene == .waiting && asks.isEmpty { clickable = false }
        default: break
        }
        if panel.ignoresMouseEvents == clickable { panel.ignoresMouseEvents = !clickable }

        if let c = closingAt, Date().timeIntervalSince(c) > 0.45 { quit() }
    }

    private func show(_ next: Scene) {
        let now = model.scene
        guard next != now else { return }
        if case .working(let a, _) = now, case .working(let b, _) = next, a != b {
            if Date().timeIntervalSince(poseAt) < 0.9 { return }   // quick tools would make it flicker
        }
        poseAt = Date()
        var sameThing = false
        if case .ask(let a, _) = now, case .ask(let b, _) = next, a.id == b.id { sameThing = true }
        if !sameThing {
            shownAt = Date()
            model.armed = false
            model.calm = false
            if next.isOpen, let name = env["NOTCH_YET_SOUND"], !name.isEmpty, name.lowercased() != "off" {
                NSSound(named: NSSound.Name(name))?.play()
            }
        }
        closingAt = next == .hidden ? Date() : nil
        let spring: Animation = next == .hidden ? .spring(response: 0.35, dampingFraction: 0.9)
            : next.isOpen ? .spring(response: 0.5, dampingFraction: 0.7) : .spring(response: 0.4, dampingFraction: 0.82)
        if next != .hidden, next.pose != now.pose || next.isOpen != now.isOpen { model.poseStart = Date() }
        withAnimation(spring) { model.scene = next }
    }

    /// Any input hides a notice. Needs no permissions: it only asks how long ago the last one was.
    private func handleInput() {
        let elapsed = Date().timeIntervalSince(shownAt)
        func touched(_ type: CGEventType) -> Bool {
            elapsed > gracePeriod && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type) < elapsed - gracePeriod
        }
        switch model.scene {
        case .notice(let s):
            guard touched(CGEventType(rawValue: ~0)!) || elapsed > maxLifetime else { return }
            if s.state == .need && s.claudePid > 0 { seen[s.id] = s.ts; return }
            for d in sessions where d.id == s.id || (s.state == .done && d.state == .done && d.title == s.title) { Store.forget(d) }
            stamp = timespec()
            reload()
        case .ask(let a, _):
            // Typing in Claude's own terminal means you're answering there: get out of the way.
            if touched(.keyDown), let front = NSWorkspace.shared.frontmostApplication?.processIdentifier, front == hostApp(of: a) {
                tucked.insert(a.id)
            }
        default: break
        }
    }

    /// The app whose window Claude runs in: the first ancestor of the hook with a Dock icon.
    private func hostApp(of a: Ask) -> pid_t {
        if let known = hostApps[a.id] { return known }
        var pid = a.hookPid
        while pid > 1, let p = procInfo(pid) {
            if NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular { break }
            pid = p.parent
        }
        hostApps[a.id] = pid > 1 ? pid : -1
        return hostApps[a.id]!
    }

    /// Lets go of the lock before looking one last time, so a hook that arrives now is never lost:
    /// either we see its file or it sees the lock free and starts a new notch.
    private func quit() {
        flock(lock, LOCK_UN)
        stamp = timespec()
        reload()
        if wanted() == .hidden || flock(lock, LOCK_EX | LOCK_NB) != 0 { exit(0) }
        closingAt = nil
    }
}

var controller: Controller?

func runUI() -> Never {
    setsid()
    let lock = Store.openLock("ui.lock")
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    controller = Controller(lock: lock)
    controller?.start()
    app.run()
    exit(0)
}

/// The notch runs as its own detached process so Claude Code never waits on it.
func startUIIfNeeded() {
    if Store.sessions.isEmpty && Store.asks.isEmpty { return }
    let fd = Store.openLock("ui.lock")
    let free = flock(fd, LOCK_EX | LOCK_NB) == 0
    close(fd)
    guard free else { return }
    let p = Process()
    p.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
    p.arguments = ["--ui"]
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { fail("couldn't start the notch: \(error)") }
}
