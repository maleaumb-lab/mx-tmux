// hover : tells the board which title-bar icon the mouse is over (tmux itself cannot see the mouse move without a button).
// It reads the pointer's position from macOS (no permission needed: position only, no clicks, no keys), turns it into a character cell of the
// Terminal window that shows a board, finds the icon there (the range=control|n marks of pane-border-format) and writes
// "<pane>-<n>" ("<pane>-r<row>" for the ↗ of a minimized tab in the boards bar, "<pane>-r<row>.<n>" for ✎ ▲ ▼ ✕ of a board there) to the global tmux option @hover; style.sh gives that icon its hover colour. Empty = no icon.
//   hover watch <pid>              runs until that process (sidebar.sh) ends
//   hover at <x> <y>              prints what is at a point of the screen, from its top left (checks)
//   hover hit <session> <col> <row>   prints what is at a cell (tests)
import AppKit
import Foundation

@discardableResult func run(_ path: String, _ args: [String]) -> String {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: path); p.arguments = args
    p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(decoding: d, as: UTF8.self)
}
let tmuxPath = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux"].first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/tmux"
func tmux(_ a: String...) -> String { run(tmuxPath, a) }

struct Icon { let first: Int, last: Int, name: String }
struct Pane { let id: String, left: Int, top: Int, width: Int, height: Int, floating: Bool, arrows: [Int], spots: [[Int]], icons: [Icon] }

/// The icons of a title: what follows align=right ends at the pane's right edge.
func icons(_ f: String, left: Int, width: Int) -> [Icon] {
    guard let r = f.range(of: "#[align=right]") else { return [] }
    var col = 0, name = "", start = 0, found: [Icon] = [], s = f[r.upperBound...]
    while let c = s.first {
        if s.hasPrefix("#["), let end = s.firstIndex(of: "]") {
            let d = s[s.index(s.startIndex, offsetBy: 2)..<end]
            if let q = d.range(of: "range=control|") { name = String(d[q.upperBound...].prefix { $0.isNumber }); start = col }
            else if d.contains("norange"), !name.isEmpty { found.append(Icon(first: start, last: col - 1, name: name)); name = "" }
            s = s[s.index(after: end)...]
        } else { _ = c; col += 1; s = s.dropFirst() }
    }
    let x = left + width - col
    return found.map { Icon(first: $0.first + x, last: $0.last + x, name: $0.name) }
}
func panes(_ session: String) -> [Pane] {
    let sep = "\u{1f}"
    let f = ["#{pane_id}", "#{pane_left}", "#{pane_top}", "#{pane_width}", "#{pane_height}", "#{pane_floating_flag}", "#{@arrows}", "#{@icons}", "#{E:pane-border-format}"].joined(separator: sep)
    return tmux("list-panes", "-t", "=\(session):", "-F", f).split(separator: "\n").compactMap { line in
        let v = line.components(separatedBy: sep)
        guard v.count == 9, let l = Int(v[1]), let t = Int(v[2]), let w = Int(v[3]), let h = Int(v[4]) else { return nil }
        return Pane(id: v[0], left: l, top: t, width: w, height: h, floating: v[5] == "1", arrows: v[6].split(separator: " ").compactMap { Int($0) }, 
                    spots: v[7].split(separator: " ").map { $0.split(separator: ":").compactMap { Int($0) } }.filter { $0.count == 4 },     // row, n, first column, last
                    icons: icons(v[8], left: l, width: w))
    }
}
func hit(_ all: [Pane], _ col: Int, _ row: Int) -> String {
    // the ↗ of a minimized tab: the last 3 columns of a row of the boards bar (sidebar.sh lists those rows in @arrows)
    let over = all.last { $0.floating && col >= $0.left - 1 && col <= $0.left + $0.width && row >= $0.top - 1 && row <= $0.top + $0.height }
    for p in over.map({ [$0] }) ?? all where p.top - 1 == row {
        if let i = p.icons.first(where: { col >= $0.first && col <= $0.last }) { return "\(p.id)-\(i.name)" }
    }
    for p in over.map({ [$0] }) ?? all where p.arrows.contains(row - p.top) && col >= p.left + p.width - 3 && col < p.left + p.width { return "\(p.id)-r\(row - p.top)" }
    // ✎ ▲ ▼ ✕ of the boards: sidebar.sh says where it drew them (@icons)
    for p in over.map({ [$0] }) ?? all { if let i = p.spots.first(where: { $0[0] == row - p.top && col - p.left >= $0[2] && col - p.left <= $0[3] }) { return "\(p.id)-r\(i[0]).\(i[1])" } }
    return ""
}

let args = CommandLine.arguments
if args.count == 5, args[1] == "hit", let c = Int(args[3]), let r = Int(args[4]) { print(hit(panes(args[2]), c, r)); exit(0) }
let at = args.count == 4 && args[1] == "at" ? (Double(args[2]), Double(args[3])) : (nil, nil)
guard at.0 != nil && at.1 != nil || args.count == 3 && args[1] == "watch", let parent = Int32(args[2].prefix { $0 != "." }) else { print("usage: hover watch <pid> | hit <session> <col> <row>"); exit(2) }

/// Terminal windows (their number) -> the terminal of the tab they show.
func terminals() -> [Int: String] {
    let s = "set o to \"\"\ntell application \"Terminal\"\nrepeat with w in windows\ntry\nset o to o & (id of w) & \" \" & (tty of selected tab of w) & linefeed\nend try\nend repeat\nend tell\no"
    var m: [Int: String] = [:]
    for l in run("/usr/bin/osascript", ["-e", s]).split(separator: "\n") { let v = l.split(separator: " "); if v.count == 2, let n = Int(v[0]) { m[n] = String(v[1]) } }
    return m
}
/// Size of a terminal in cells and in points.
func grid(_ tty: String) -> winsize? {
    let fd = open(tty, O_RDONLY | O_NOCTTY | O_NONBLOCK); guard fd >= 0 else { return nil }
    defer { close(fd) }
    var w = winsize(); return ioctl(fd, TIOCGWINSZ, &w) == 0 && w.ws_xpixel > 0 && w.ws_col > 0 && w.ws_row > 0 ? w : nil
}

let pad = 10.0                     // Terminal's margin around the text
var shown = "", last = NSPoint(x: -1, y: -1), ttys: [Int: String] = [:], ttysAt = Date.distantPast
var sessions: [String: String] = [:], model: [Pane] = [], modelOf = "", modelAt = Date.distantPast
func show(_ v: String) {
    if v == shown { return }
    let was = shown; shown = v; _ = tmux("set", "-g", "@hover", v)
    // the boards bar draws its ↗ and the icons of the boards itself: tell it (key h), once per bar
    for p in Set([was, v].filter { $0.contains("-r") }.map { String($0.prefix { $0 != "-" }) }) { _ = tmux("send-keys", "-t", p, "h") }
}

func look(_ m: NSPoint) -> String {
    guard let screen = NSScreen.screens.first else { return "" }
    let x = Double(m.x), y = Double(screen.frame.height - m.y)      // from the top of the main screen, like window bounds
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return "" }
    for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
        guard let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d), b.contains(CGPoint(x: x, y: y)) else { continue }
        guard (w[kCGWindowOwnerName as String] as? String) == "Terminal", let n = w[kCGWindowNumber as String] as? Int else { return "" }
        let now = Date()
        if now.timeIntervalSince(ttysAt) > (ttys[n] == nil ? 3 : 60) {
            ttys = terminals(); ttysAt = now; sessions = [:]
        }
        guard let tty = ttys[n], let g = grid(tty) else { return "" }
        let full = NSScreen.screens.contains { $0.frame.size == b.size }
        let cw = Double(g.ws_xpixel) / Double(g.ws_col), ch = Double(g.ws_ypixel) / Double(g.ws_row)
        let top = full ? pad : Double(b.height) - Double(g.ws_ypixel) - pad
        let col = Int(((x - Double(b.minX) - pad) / cw).rounded(.down)), row = Int(((y - Double(b.minY) - top) / ch).rounded(.down))
        if row < 0 || col < 0 { return "" }
        if now.timeIntervalSince(modelAt) > 1 {       // the board may have changed: at most once a second, only while the mouse moves over it
            sessions = [:]
            for l in tmux("list-clients", "-F", "#{client_tty} #{client_session}").split(separator: "\n") { let v = l.split(separator: " ", maxSplits: 1); if v.count == 2 { sessions[String(v[0])] = String(v[1]) } }
            guard let s = sessions[tty] else { model = []; modelAt = now; return "" }
            model = panes(s); modelOf = tty; modelAt = now
        }
        return modelOf == tty ? hit(model, col, row) : ""
    }
    return ""
}
if let x = at.0, let y = at.1 { print(look(NSPoint(x: x, y: Double(NSScreen.screens.first?.frame.height ?? 0) - y))); exit(0) }
_ = tmux("set", "-g", "@hover", "")
var ticks = 0
while true {
    autoreleasepool {
        let m = NSEvent.mouseLocation
        if m != last, NSEvent.pressedMouseButtons == 0 { last = m;      // (not during a drag: every change redraws the window)
            show(look(m)) }
    }
    ticks += 1
    if ticks % 25 == 0, kill(parent, 0) != 0 { show(""); exit(0) }
    usleep(shown.isEmpty ? 80_000 : 50_000)
}
