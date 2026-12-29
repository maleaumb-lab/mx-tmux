// MultitaskTmux Settings: a thin SwiftUI front-end over the board's scripts.
// The scripts (settings.sh, layout.sh, icon.sh) stay the single source of truth:
// this window only reads `settings.sh resolve`, previews unsaved choices, and calls the scripts to save.
import AppKit
import SwiftUI

// MARK: - Scripts

enum Scripts {
    static var root: String {
        if let r = ProcessInfo.processInfo.environment["MT_ROOT"] { return r }
        return (NSHomeDirectory() as NSString).appendingPathComponent(".config/tmux-board")
    }

    @discardableResult
    static func run(_ script: String, _ args: [String]) -> (code: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = [(root as NSString).appendingPathComponent(script)] + args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return (127, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}

// MARK: - Palette (tmux colour names -> RGB)

enum Palette {
    // macOS Terminal "Basic" profile ANSI colours (colour0-15 and names)
    static let basic: [UInt32] = [0x000000, 0x990000, 0x00A600, 0x999900, 0x0000B2, 0xB200B2, 0x00A6B2, 0xBFBFBF,
                                  0x666666, 0xE50000, 0x00D900, 0xE5E500, 0x0000FF, 0xE500E5, 0x00E5E5, 0xE5E5E5]
    static let names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]

    static func rgb(_ name: String) -> UInt32 {
        let n = name.lowercased()
        if n.hasPrefix("#"), n.count == 7, let v = UInt32(n.dropFirst(), radix: 16) { return v }
        if n.hasPrefix("colour"), let i = Int(n.dropFirst(6)), (0...255).contains(i) { return xterm(i) }
        if n == "default" { return 0xE5E5E5 }
        if n.hasPrefix("bright"), let i = names.firstIndex(of: String(n.dropFirst(6))) { return basic[i + 8] }
        if let i = names.firstIndex(of: n) { return basic[i] }
        return 0xE5E5E5
    }

    static func xterm(_ i: Int) -> UInt32 {
        if i < 16 { return basic[i] }
        if i >= 232 { let v = UInt32(8 + (i - 232) * 10); return v << 16 | v << 8 | v }
        let c = i - 16, steps: [UInt32] = [0, 95, 135, 175, 215, 255]
        return steps[c / 36] << 16 | steps[(c / 6) % 6] << 8 | steps[c % 6]
    }

    static func hex(_ name: String) -> String { String(format: "#%06x", rgb(name)) }

    static func color(_ name: String) -> Color {
        let v = rgb(name)
        return Color(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    static func name(of c: Color) -> String {
        let ns = NSColor(c).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        return String(format: "#%02x%02x%02x", Int(round(ns.redComponent * 255)), Int(round(ns.greenComponent * 255)),
                      Int(round(ns.blueComponent * 255)))
    }
}

// MARK: - Model

final class Model: ObservableObject {
    @Published var colours: [String: String] = [:]
    @Published var shades: [String: String] = ["input": "colour52", "review": "colour17"]
    @Published var alerts: [String: Any] = [:]
    @Published var notifications: [String: Any] = [:]
    @Published var layoutMode = "grid"
    @Published var bannerHeight = 12
    @Published var defaultLLM = "shell"
    @Published var icon = "10"
    @Published var icons: [String] = []
    @Published var preview: [String: String] = [:]      // unsaved hover values: key -> colour
    @Published var status = ""
    @Published var busy = false

    static let colourKeys: [(String, String)] = [
        ("highlight", "Highlight (focused border)"), ("title_active", "Title text (focused)"),
        ("title", "Title text (others)"), ("path", "Folder name"), ("input", "Needs input badge"),
        ("review", "Ready for review badge"), ("working", "Working"),
    ]
    static let swatches = ["colour220", "colour214", "colour196", "colour160", "colour41", "colour34",
                           "colour39", "colour27", "colour135", "colour211", "colour245", "colour255"]

    func load() {
        let r = Scripts.run("settings.sh", ["resolve"])
        guard let d = r.out.data(using: .utf8),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            status = "Could not read the settings"; return
        }
        colours = (j["colours"] as? [String: String]) ?? [:]
        shades = (j["shades"] as? [String: String]) ?? shades
        alerts = (j["alerts"] as? [String: Any]) ?? [:]
        notifications = (j["notifications"] as? [String: Any]) ?? [:]
        let lay = (j["layout"] as? [String: Any]) ?? [:]
        layoutMode = (lay["mode"] as? String) ?? "grid"
        bannerHeight = (lay["banner_height"] as? Int) ?? 12
        let savedLLM = (j["llm"] as? [String: String])?["default"] ?? "shell"
        defaultLLM = ["claude", "codex", "perplexity", "gemini", "shell"].contains(savedLLM) ? savedLLM : "shell"
        icon = ((j["app"] as? [String: Any])?["icon"] as? String) ?? "current"
        icons = (j["icons"] as? [String]) ?? []
    }

    func colour(_ key: String) -> String { preview[key] ?? colours[key] ?? "default" }

    func alert(_ state: String, _ opt: String) -> Bool { ((alerts[state] as? [String: Any])?[opt] as? Bool) ?? false }
    var alertsOn: Bool { (alerts["enabled"] as? Bool) ?? true }

    func notify(_ key: String) -> Bool { (notifications[key] as? Bool) ?? false }

    private let queue = DispatchQueue(label: "multitasktmux.scripts")   // one write at a time, in click order
    private var pending = 0
    private var pendingIcon: String?
    private var iconRunning = false

    /// Run a script off the main thread (serially), then reload from the scripts (never from local state).
    func apply(_ script: String, _ args: [String], done: String) {
        pending += 1; busy = true; status = "Applying…"
        queue.async {
            let r = Scripts.run(script, args)
            DispatchQueue.main.async {
                self.pending -= 1; self.busy = self.pending > 0 || self.iconRunning
                self.status = r.code == 0 ? done : "That did not work (\(script) \(args.first ?? ""))"
                self.preview = [:]
                self.load()
            }
        }
    }

    /// Icon clicks: show the choice at once; only the most recent pending choice is applied.
    func chooseIcon(_ i: String) {
        icon = i; pendingIcon = i
        guard !iconRunning else { return }
        iconRunning = true; busy = true; status = "Applying icon…"
        queue.async { self.drainIcons() }
    }

    private func drainIcons() {
        var next: String?
        DispatchQueue.main.sync { next = self.pendingIcon; self.pendingIcon = nil }
        guard let i = next else {
            DispatchQueue.main.async {
                self.iconRunning = false; self.busy = self.pending > 0
                self.status = "App icon updated (Dock and Desktop)"; self.load()
            }
            return
        }
        Scripts.run("icon.sh", [i])
        drainIcons()
    }
}

// MARK: - Mock board tab (the live preview)

struct MockTab: View {
    @ObservedObject var m: Model
    var state: String          // input | review | working
    var acknowledged: Bool
    @State private var blinkOn = true
    let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var showBadge: Bool {   // style.sh: "working" always shows; badges follow the alert settings
        state == "working" || (m.alertsOn && m.alert(state, "badge") && !(state == "review" && acknowledged))
    }
    var alerting: Bool { m.alertsOn && state != "working" && !acknowledged }
    var outlined: Bool { alerting && (m.alert(state, "blink") ? blinkOn : m.alert(state, "outline")) }   // alerts.sh: blink wins
    var filled: Bool { alerting && m.alert(state, "fill") }
    var border: Color { outlined ? Palette.color(m.colour(state)) : Palette.color(m.colour("highlight")) }

    var body: some View {
        let mono = Font.system(size: 13, design: .monospaced)
        VStack(spacing: 0) {
            // dashboard title bar
            HStack(spacing: 6) {
                Text("─ DASHBOARD").foregroundColor(Palette.color(m.colour("title")))
                Spacer()
                Text("✎ Rename").foregroundColor(Palette.color("colour245"))
                Text(" ⚙ Settings ").bold().foregroundColor(Palette.color(m.colour("highlight")))
                    .background(Color(red: 0x3d / 255, green: 0x32 / 255, blue: 0x14 / 255))
            }.font(mono).padding(.horizontal, 8).padding(.vertical, 3)
            HStack(spacing: 6) {
                Text("▶ T3").bold()
                Text(state == "input" ? " ✋ NEEDS INPUT " : state == "review" ? (acknowledged ? "✔ seen" : " ✔ REVIEW ") : "● working")
                    .foregroundColor(state == "working" || (state == "review" && acknowledged) ? Palette.color(state == "working" ? m.colour("working") : "colour245") : .white)
                    .background(state == "working" || (state == "review" && acknowledged) ? Color.clear : Palette.color(m.colour(state)))
                Text("my-project").foregroundColor(Palette.color("colour245"))
                Spacer()
            }.font(mono).padding(.horizontal, 8).padding(.bottom, 6)
            // the tab itself
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text("─").foregroundColor(border)
                    Text("T3 · CRM import").bold().foregroundColor(Palette.color(m.colour("title_active")))
                    if showBadge {
                        if state == "working" {
                            Text("● working").foregroundColor(Palette.color(m.colour("working")))
                        } else {
                            Text(state == "input" ? " ✋ NEEDS INPUT " : " ✔ READY FOR REVIEW ").bold()
                                .foregroundColor(.white).background(Palette.color(m.colour(state)))
                        }
                    }
                    Text("my-project").foregroundColor(Palette.color(m.colour("path")))
                    Rectangle().fill(border).frame(height: 1)
                    HStack(spacing: 6) {
                        Text("◉").foregroundColor(Palette.color("colour39")).help("Pop-out (full size)")
                        Text("⌃⌄").foregroundColor(Palette.color("colour245")).help("Move (up / down)")
                        Text("✎").foregroundColor(Palette.color("colour245")).help("Rename (✳ asks Claude)")
                        Text("+").bold().foregroundColor(Palette.color("colour41")).help("New tab (next to the centre)")
                        Text("⇱").foregroundColor(Palette.color("colour245")).help("Own board (click twice)")
                        Text("✕").bold().foregroundColor(Palette.color("colour196")).help("Close (click twice)")
                    }
                }.font(mono)
                Text("❯ Summarise the import errors and fix the CSV mapping")
                    .font(mono).foregroundColor(Palette.color("colour250")).padding(.top, 8)
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 96, alignment: .topLeading)
            .background(filled ? Palette.color(state == "input" ? m.shades["input"] ?? "colour52" : m.shades["review"] ?? "colour17")
                               : Color(red: 0.12, green: 0.12, blue: 0.13))
            .overlay(Rectangle().stroke(border, lineWidth: 1.5))
        }
        .background(Color(red: 0.12, green: 0.12, blue: 0.13))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .onReceive(timer) { _ in blinkOn.toggle() }
    }
}

// MARK: - Sections

struct PreviewHeader: View {
    @ObservedObject var m: Model
    @Binding var state: String
    @Binding var acknowledged: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Preview").font(.headline)
                Spacer()
                Picker("", selection: $state) {
                    Text("Needs input").tag("input"); Text("Ready for review").tag("review"); Text("Working").tag("working")
                }.pickerStyle(.segmented).frame(width: 340)
            }
            MockTab(m: m, state: state, acknowledged: acknowledged)
        }
    }
}

struct ColoursView: View {
    @ObservedObject var m: Model
    @State private var custom: [String: Color] = [:]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Model.colourKeys, id: \.0) { key, label in
                HStack(spacing: 6) {
                    Circle().fill(Palette.color(m.colours[key] ?? "default")).frame(width: 18, height: 18)
                        .overlay(Circle().stroke(Color.primary.opacity(0.4)))
                    Text(label).frame(width: 190, alignment: .leading)
                    ForEach(Model.swatches, id: \.self) { s in
                        let current = m.colours[key] == s
                        RoundedRectangle(cornerRadius: 4).fill(Palette.color(s)).frame(width: 22, height: 22)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(current ? Color.accentColor : .clear, lineWidth: 2))
                            .onHover { inside in if inside { m.preview[key] = s } else if m.preview[key] == s { m.preview[key] = nil } }
                            .onTapGesture { m.apply("settings.sh", ["pick", "colours.\(key)", s], done: "\(label) updated") }
                            .help(s)
                    }
                    ColorPicker("", selection: Binding(
                        get: { custom[key] ?? Palette.color(m.colours[key] ?? "default") },
                        set: { c in custom[key] = c; m.preview[key] = Palette.name(of: c) }), supportsOpacity: false)
                        .labelsHidden().frame(width: 30)
                    if let c = custom[key] {
                        Button("Use") {
                            m.apply("settings.sh", ["pick", "colours.\(key)", Palette.name(of: c)], done: "\(label) updated")
                            custom[key] = nil
                        }
                    }
                }
            }
            Text("Hover a swatch to preview it, click to apply. The last button picks any colour.")
                .font(.caption).foregroundColor(.secondary)
        }
    }
}

struct AlertsView: View {
    @ObservedObject var m: Model
    @Binding var acknowledged: Bool
    func toggle(_ key: String) { m.apply("settings.sh", ["toggle", key], done: "Alerts updated") }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Alerts on", isOn: Binding(get: { m.alertsOn }, set: { _ in toggle("alerts.enabled") }))
            HStack {
                Text("Presets:")
                Button("All") { m.apply("settings.sh", ["preset", "all"], done: "Preset: All") }
                Button("Badge only") { m.apply("settings.sh", ["preset", "badge"], done: "Preset: Badge only") }
                Button("None") { m.apply("settings.sh", ["preset", "none"], done: "Preset: None") }
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow { Text(""); Text("Badge"); Text("Fill"); Text("Outline"); Text("Blink") }.font(.caption)
                ForEach(["input", "review"], id: \.self) { st in
                    GridRow {
                        Text(st == "input" ? "Needs input" : "Ready for review")
                        ForEach(["badge", "fill", "outline", "blink"], id: \.self) { opt in
                            Toggle("", isOn: Binding(get: { m.alert(st, opt) }, set: { _ in toggle("alerts.\(st).\(opt)") }))
                                .labelsHidden()
                        }
                    }
                }
            }.disabled(!m.alertsOn)
            Toggle("Simulate: click into the tab (acknowledge)", isOn: $acknowledged)
            Text("Clicking into a tab stops fill, outline and blink. A review's badge also disappears; an input keeps its badge until answered.")
                .font(.caption).foregroundColor(.secondary)
        }
    }
}

struct NotificationsView: View {
    @ObservedObject var m: Model
    func item(_ title: String, _ key: String) -> some View {
        Toggle(title, isOn: Binding(get: { m.notify(key) }, set: { _ in m.apply("settings.sh", ["toggle", "notifications.\(key)"], done: "Notifications updated") }))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            item("Mac notifications", "enabled")
            VStack(alignment: .leading, spacing: 8) {
                Text("Tell me when a tab").font(.caption).foregroundColor(.secondary)
                item("needs my input", "input")
                item("has something ready for review (a file, a plan)", "review")
                item("is done (an answer)", "done")
                Divider().frame(width: 320)
                item("Play a sound", "sound")
            }.padding(.leading, 20).disabled(!m.notify("enabled"))
            Text("Off: nothing pops up on the Mac. The board itself still shows what every tab is doing.")
                .font(.caption).foregroundColor(.secondary)
        }
    }
}

struct MiniLayout: View {
    var banner: Bool
    var selected: Bool
    var bannerHeight = 12
    var body: some View {
        let gold = Color(red: 0.9, green: 0.71, blue: 0.23), tile = Color(white: 0.35)
        VStack(spacing: 3) {
            if banner {
                HStack(spacing: 3) { ForEach(0..<3) { _ in VStack(spacing: 3) { tile; tile } } }
                gold.frame(height: bannerHeight == 10 ? 18 : bannerHeight == 14 ? 26 : 22)
            } else {
                HStack(spacing: 3) {
                    tile
                    VStack(spacing: 3) { tile; gold; tile }
                    tile
                }
            }
        }
        .padding(6).frame(width: 150, height: 100)
        .background(Color(white: 0.12)).clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
    }
}

struct LayoutView: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 24) {
                ForEach([("grid", "Grid: dashboard in the centre"), ("banner", "Banner: dashboard at the bottom")], id: \.0) { mode, label in
                    VStack {
                        MiniLayout(banner: mode == "banner", selected: m.layoutMode == mode, bannerHeight: m.bannerHeight)
                        Text(label).font(.caption)
                    }.onTapGesture { m.apply("settings.sh", ["layout", mode], done: "Layout: \(mode)") }
                }
            }
            HStack {
                Text("Banner height")
                Picker("", selection: Binding(get: { m.bannerHeight },
                                              set: { h in m.apply("settings.sh", ["height", "\(h)"], done: "Banner height \(h)") })) {
                    Text("10 rows").tag(10); Text("12 rows").tag(12); Text("14 rows").tag(14)
                }.pickerStyle(.segmented).frame(width: 260)
            }
            Text("Switching layout never closes or restarts a terminal.").font(.caption).foregroundColor(.secondary)
        }
    }
}

struct SessionsView: View {
    @ObservedObject var m: Model

    var body: some View {
        Picker("Default LLM", selection: Binding(
            get: { m.defaultLLM },
            set: { m.apply("settings.sh", ["llm", $0], done: "Default saved") }
        )) {
            Text("Claude Code").tag("claude")
            Text("Codex").tag("codex")
            Text("Perplexity").tag("perplexity")
            Text("Antigravity").tag("gemini")
            Text("Mistral").tag("mistral")
            Text("Grok").tag("grok")
            Text("Ollama").tag("ollama")
            Text("DeepSeek").tag("deepseek")
            Text("Jev").tag("jev")
            Text("Shell").tag("shell")
        }
        .pickerStyle(.radioGroup)
        .disabled(m.busy)
    }
}

struct IconsView: View {
    @ObservedObject var m: Model
    func path(_ i: String) -> String {
        (Scripts.root as NSString).appendingPathComponent(i == "current" ? "app/icon-options/current.png" : "app/icon-options/option_\(i).png")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(118), spacing: 14), count: 5), spacing: 14) {
                ForEach(m.icons, id: \.self) { i in
                    VStack(spacing: 4) {
                        if let img = NSImage(contentsOfFile: path(i)) {
                            Image(nsImage: img).resizable().frame(width: 96, height: 96)
                        } else {
                            RoundedRectangle(cornerRadius: 18).fill(Color.gray.opacity(0.3)).frame(width: 96, height: 96)
                        }
                        Text(i == "current" ? "Current" : "Option \(i)").font(.caption)
                    }
                    .padding(6)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(m.icon == i ? Color.accentColor : .clear, lineWidth: 3))
                    .onTapGesture { m.chooseIcon(i) }
                }
            }
            Text("Click an icon to use it. The Dock refreshes for about a second.").font(.caption).foregroundColor(.secondary)
        }
    }
}

// MARK: - Window

struct ContentView: View {
    @ObservedObject var m: Model
    @State var section: String
    var snapshot = false     // ImageRenderer cannot draw ScrollView contents
    @State private var state = "input"
    @State private var acknowledged = false
    @State private var confirmReset = false
    let sections = [("Colours", "paintpalette"), ("Alerts", "exclamationmark.bubble"), ("Notifications", "bell.badge"), ("Layout", "rectangle.split.3x3"), ("Sessions", "terminal"), ("App icon", "app.badge")]

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("MultitaskTmux").font(.headline).padding(.bottom, 8)
                ForEach(sections, id: \.0) { name, symbol in
                    Label(name, systemImage: symbol)
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(section == name ? Color.accentColor.opacity(0.25) : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onTapGesture { section = name }
                }
                Spacer()
                Button("Reset to defaults") { confirmReset = true }
                    .alert("Reset every setting to its default?", isPresented: $confirmReset) {
                        Button("Reset", role: .destructive) { m.apply("settings.sh", ["reset"], done: "Defaults restored") }
                        Button("Cancel", role: .cancel) {}
                    }
            }
            .padding(14).frame(width: 190).background(Color.primary.opacity(0.04))
            VStack(alignment: .leading, spacing: 16) {
                PreviewHeader(m: m, state: $state, acknowledged: $acknowledged)
                Divider()
                if snapshot { sectionView } else { ScrollView { sectionView } }
                Text(m.status).font(.caption).foregroundColor(.secondary)
            }.padding(18)
        }
        .frame(minWidth: 940, minHeight: 640)
    }
}

extension ContentView {
    @ViewBuilder var sectionView: some View {
        Group {
            switch section {
            case "Alerts": AlertsView(m: m, acknowledged: $acknowledged)
            case "Notifications": NotificationsView(m: m)
            case "Layout": LayoutView(m: m)
            case "Sessions": SessionsView(m: m)
            case "App icon": IconsView(m: m)
            default: ColoursView(m: m)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct SettingsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Model()

    init() { CLI.handleIfNeeded() }

    var body: some Scene {
        WindowGroup("MultitaskTmux Settings") {
            ContentView(m: model, section: "Colours")
                .onAppear { model.load() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.load() }
        }
        .windowResizability(.contentMinSize)
    }
}

// MARK: - Headless modes (tests and visual checks)

enum CLI {
    static func handleIfNeeded() {
        let a = CommandLine.arguments
        guard a.count > 1 else { return }
        switch a[1] {
        case "--selftest":
            if a.count > 3, a[2] == "palette" { print(Palette.hex(a[3])); exit(0) }
            let m = Model(); m.load()
            print("ok colours=\(m.colours.count) icons=\(m.icons.count) notifications=\(m.notifications.count) layout=\(m.layoutMode) llm=\(m.defaultLLM)")
            exit(m.colours.count >= 7 && !m.icons.isEmpty ? 0 : 1)
        case "--snapshot":   // --snapshot <Section> <out.png>
            guard a.count > 3 else { exit(2) }
            DispatchQueue.main.async {
                let m = Model(); m.load()
                let view = ContentView(m: m, section: a[2], snapshot: true).frame(width: 960, height: 680)
                    .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark)
                let r = ImageRenderer(content: view); r.scale = 1.5
                if let img = r.nsImage, let tiff = img.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: a[3])); exit(0)
                }
                exit(1)
            }
            NSApplication.shared.run()
        default: return
        }
    }
}
