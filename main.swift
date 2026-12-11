// LlamaToggle: a tiny menu bar app that starts and stops a local llama-server.
import AppKit
import Darwin

// MARK: - Settings (edit these, then run ./build.sh again)

let serverBinary = "/opt/homebrew/bin/llama-server"
let modelDir = NSHomeDirectory() + "/models/Qwen4-35B-A3B-Uncensored-GGUF"
let port = 8080
let serverArgs = [
    "-m", modelDir + "/Qwen4-35B-A3B-Uncensored-AD-IQ3_S-00001-of-00002.gguf",
    "--alias", "qwen4-uncensored",
    "--jinja",
    "-ngl", "99",
    "-c", "65536",
    "-fa", "on",
    "--host", "127.0.0.1",
    "--port", String(port),
    // Refuse requests from web pages. Without this, any site open in a browser
    // could call the local model and read its replies.
    "--cors-origins", "localhost",
]
let healthURL = URL(string: "http://127.0.0.1:\(port)/health")!
let logURL = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/LlamaToggle.log")
let pidFileURL = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/LlamaToggle/server.pid")
let stopTimeout: TimeInterval = 10  // seconds to wait after SIGTERM before SIGKILL

// MARK: - Menu bar icon

/// A small toggle whose knob carries an L, matching the app icon. Drawn in code as a
/// template image so it stays sharp and follows the light/dark menu bar automatically.
/// `knob` is the knob position from 0 (left, off) to 1 (right, on). `filled` draws the
/// solid "on" track; otherwise the track is an outline.
func toggleIcon(knob: CGFloat, filled: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 26, height: 16), flipped: false) { _ in
        let track = NSRect(x: 1, y: 1.5, width: 24, height: 13)
        let radius = track.height / 2
        let knobRadius: CGFloat = filled ? 5.3 : 4.0
        let minX = track.minX + radius, maxX = track.maxX - radius
        let center = NSPoint(x: minX + (maxX - minX) * knob, y: track.midY)
        let knobRect = NSRect(x: center.x - knobRadius, y: center.y - knobRadius,
                              width: knobRadius * 2, height: knobRadius * 2)
        NSColor.black.set()
        if filled {
            // Solid track with the knob punched out, and the L drawn inside the knob.
            let body = NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius)
            body.append(NSBezierPath(ovalIn: knobRect))
            body.windingRule = .evenOdd
            body.fill()
            lShape(center: center, r: knobRadius).fill()
        } else {
            // Outlined track with a solid knob that has the L cut out of it.
            let inset: CGFloat = 0.7
            let outline = NSBezierPath(roundedRect: track.insetBy(dx: inset, dy: inset),
                                       xRadius: radius - inset, yRadius: radius - inset)
            outline.lineWidth = inset * 2
            outline.stroke()
            let knobPath = NSBezierPath(ovalIn: knobRect)
            knobPath.append(lShape(center: center, r: knobRadius))
            knobPath.windingRule = .evenOdd
            knobPath.fill()
        }
        return true
    }
    image.isTemplate = true
    return image
}

/// One frame of the loading/stopping spinner: the outlined track with a rotating
/// three-quarter ring in the middle, where the knob would be.
func spinnerIcon(angle: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: 26, height: 16), flipped: false) { _ in
        let track = NSRect(x: 1, y: 1.5, width: 24, height: 13)
        let radius = track.height / 2
        let inset: CGFloat = 0.7
        NSColor.black.set()
        let outline = NSBezierPath(roundedRect: track.insetBy(dx: inset, dy: inset),
                                   xRadius: radius - inset, yRadius: radius - inset)
        outline.lineWidth = inset * 2
        outline.stroke()

        let ring = NSBezierPath()
        ring.appendArc(withCenter: NSPoint(x: track.midX, y: track.midY), radius: 3.4,
                       startAngle: angle, endAngle: angle + 270, clockwise: false)
        ring.lineWidth = 1.6
        ring.lineCapStyle = .round
        ring.stroke()
        return true
    }
    image.isTemplate = true
    return image
}

/// The L from the app icon (assets/logo.svg), scaled to a knob of radius `r`.
func lShape(center c: NSPoint, r: CGFloat) -> NSBezierPath {
    let left = c.x - 0.373 * r, stemRight = c.x - 0.027 * r, right = c.x + 0.427 * r
    let top = c.y + 0.555 * r, barTop = c.y - 0.173 * r, bottom = c.y - 0.555 * r
    let path = NSBezierPath()
    path.move(to: NSPoint(x: left, y: top))
    path.line(to: NSPoint(x: stemRight, y: top))
    path.line(to: NSPoint(x: stemRight, y: barTop))
    path.line(to: NSPoint(x: right, y: barTop))
    path.line(to: NSPoint(x: right, y: bottom))
    path.line(to: NSPoint(x: left, y: bottom))
    path.close()
    return path
}

// MARK: - App

enum ServerState { case stopped, loading, running, stopping }

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "", action: #selector(toggle), keyEquivalent: "")
    private var process: Process?
    private var pollTimer: Timer?
    private var stopRequested = false
    private var lastError: String?
    private var signalSources: [DispatchSourceSignal] = []
    private var state = ServerState.stopped { didSet { refresh() } }
    private let offIcon = toggleIcon(knob: 0, filled: false)
    private let onIcon = toggleIcon(knob: 1, filled: true)
    // Clockwise spinner: 16 frames, one full turn per second.
    private let spinnerFrames = (0..<16).map { spinnerIcon(angle: CGFloat(-$0) * 360 / 16) }
    private var spinnerTimer: Timer?
    private var spinnerFrame = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSignalHandlers()
        killOrphanedServer()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let menu = NSMenu()
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        toggleItem.target = self
        menu.addItem(statusLine)
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(item("Open Log", #selector(openLog), key: "l"))
        menu.addItem(item("Quit", #selector(quit), key: "q"))
        statusItem.menu = menu

        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopServer(wait: true)
    }

    private func item(_ title: String, _ action: Selector, key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    // MARK: Signals and orphan cleanup

    /// Quit cleanly (stopping the server) on SIGTERM/SIGINT/SIGHUP, e.g. from `pkill` or logout.
    /// A no-op C handler is used instead of SIG_IGN so llama-server doesn't inherit "ignore SIGTERM".
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig) { _ in }
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
    }

    /// If a previous run crashed or was force-quit, its llama-server may still be running.
    /// Stop it so it doesn't hold memory and the port.
    private func killOrphanedServer() {
        defer { try? FileManager.default.removeItem(at: pidFileURL) }
        guard let text = try? String(contentsOf: pidFileURL, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0
        else { return }

        // Only touch the PID if it is still a llama-server (PIDs get reused).
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return }
        let running = URL(fileURLWithPath: String(cString: buf)).resolvingSymlinksInPath().path
        let expected = URL(fileURLWithPath: serverBinary).resolvingSymlinksInPath().path
        guard running == expected else { return }

        kill(pid, SIGTERM)
        let deadline = Date().addingTimeInterval(stopTimeout)
        while kill(pid, 0) == 0 && Date() < deadline { usleep(100_000) }
        if kill(pid, 0) == 0 { kill(pid, SIGKILL) }
    }

    // MARK: Actions

    @objc private func toggle() {
        if process == nil { startServer() } else { stopServer(wait: false) }
    }

    @objc private func openLog() {
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        NSWorkspace.shared.open(logURL)
    }

    @objc private func quit() {
        NSApp.terminate(nil)  // applicationWillTerminate stops the server
    }

    // MARK: Server control

    private func startServer() {
        FileManager.default.createFile(atPath: logURL.path, contents: nil)  // fresh log each start
        guard let log = try? FileHandle(forWritingTo: logURL) else {
            lastError = "can't write log file"
            refresh()
            return
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: serverBinary)
        p.arguments = serverArgs
        p.standardOutput = log
        p.standardError = log
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async { self?.serverExited(proc) }
        }

        do {
            try p.run()
        } catch {
            lastError = error.localizedDescription
            refresh()
            return
        }

        process = p
        writePidFile(p.processIdentifier)
        stopRequested = false
        lastError = nil
        state = .loading

        // .common mode so polling continues while the menu is open.
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.pollHealth() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopServer(wait: Bool) {
        guard let p = process, p.isRunning else { return }
        stopRequested = true
        pollTimer?.invalidate()
        pollTimer = nil
        p.terminate()  // SIGTERM: llama-server shuts down cleanly

        if wait {
            let deadline = Date().addingTimeInterval(5)
            while p.isRunning && Date() < deadline { usleep(50_000) }
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            try? FileManager.default.removeItem(at: pidFileURL)
        } else {
            state = .stopping
            DispatchQueue.main.asyncAfter(deadline: .now() + stopTimeout) {
                if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            }
        }
    }

    private func serverExited(_ proc: Process) {
        guard proc === process else { return }
        process = nil
        pollTimer?.invalidate()
        pollTimer = nil
        try? FileManager.default.removeItem(at: pidFileURL)
        if !stopRequested {
            let code = proc.terminationStatus
            lastError = proc.terminationReason == .uncaughtSignal
                ? "server killed by signal \(code), see log"
                : "server exited with code \(code), see log"
        }
        state = .stopped
    }

    private func pollHealth() {
        guard let p = process else { return }
        var req = URLRequest(url: healthURL)
        req.timeoutInterval = 1
        URLSession.shared.dataTask(with: req) { [weak self] _, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async {
                // Ignore replies for an old process or that arrive after Stop was clicked.
                guard let self, ok, self.process === p, !self.stopRequested, self.state == .loading
                else { return }
                self.pollTimer?.invalidate()
                self.pollTimer = nil
                self.state = .running
            }
        }.resume()
    }

    private func writePidFile(_ pid: pid_t) {
        try? FileManager.default.createDirectory(
            at: pidFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? String(pid).write(to: pidFileURL, atomically: true, encoding: .utf8)
    }

    // MARK: UI

    private func refresh() {
        var icon: NSImage?  // nil while the spinner animates
        toggleItem.isEnabled = true
        switch state {
        case .stopped:
            icon = offIcon
            statusLine.title = lastError.map { "Stopped: \($0)" } ?? "Qwen4 server: stopped"
            toggleItem.title = "Start Server"
        case .loading:
            statusLine.title = "Loading model…"
            toggleItem.title = "Stop Server"
        case .running:
            icon = onIcon
            statusLine.title = "Running on 127.0.0.1:\(port)"
            toggleItem.title = "Stop Server"
        case .stopping:
            statusLine.title = "Stopping…"
            toggleItem.title = "Stop Server"
            toggleItem.isEnabled = false
        }
        if let icon {
            stopSpinner()
            statusItem.button?.image = icon
        } else {
            startSpinner()
        }
        statusItem.button?.setAccessibilityLabel("LlamaToggle: \(statusLine.title)")
        statusItem.button?.toolTip = statusLine.title
    }

    private func startSpinner() {
        guard spinnerTimer == nil else { return }
        statusItem.button?.image = spinnerFrames[spinnerFrame]
        // .common mode so it keeps spinning while the menu is open.
        let timer = Timer(timeInterval: 1.0 / Double(spinnerFrames.count), repeats: true) { [weak self] _ in
            guard let self else { return }
            self.spinnerFrame = (self.spinnerFrame + 1) % self.spinnerFrames.count
            self.statusItem.button?.image = self.spinnerFrames[self.spinnerFrame]
        }
        RunLoop.main.add(timer, forMode: .common)
        spinnerTimer = timer
    }

    private func stopSpinner() {
        spinnerTimer?.invalidate()
        spinnerTimer = nil
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
app.run()
