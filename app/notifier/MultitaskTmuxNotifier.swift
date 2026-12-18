// MultitaskTmux Notifier: posts a Mac notification as its own app, so the icon on the left of the banner is this
// bundle's icon. The same program is built into two bundles (build.sh): "MultitaskTmux Notifier.app" (board logo) and
// "CRM Notifier.app" (CRM logo). Called by notify.py:
//   <App>/Contents/MacOS/MultitaskTmuxNotifier post <spec.json>   -> prints "sent" (exit 0), "denied" (3), "no answer" (4)
//   <App>/Contents/MacOS/MultitaskTmuxNotifier status              -> authorized | denied | notDetermined | provisional
// The spec is a small file in state/notify/: title, subtitle, message, group (one banner per group: a new one replaces
// the old), sound, action (button title), click / act (lists of argument lists run when the banner or its button is
// clicked: programs with arguments, never a shell line), env. Posting ends at once; a click makes macOS start this
// app again, which reads the spec named in the notification, runs its commands and ends.
import AppKit
import UserNotifications

struct Spec: Decodable {
    let title: String?, subtitle: String?, message: String, group: String?, sound: Bool?, action: String?
    let click: [[String]]?, act: [[String]]?, env: [String: String]?
}

func readSpec(_ path: String?) -> Spec? {
    guard let path = path, let d = FileManager.default.contents(atPath: path) else { return nil }
    return try? JSONDecoder().decode(Spec.self, from: d)
}

func runSteps(_ steps: [[String]]?, _ env: [String: String]?) {
    for argv in steps ?? [] {
        guard let exe = argv.first, exe.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: exe) else { continue }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = Array(argv.dropFirst())
        var e = ProcessInfo.processInfo.environment
        e["PATH"] = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        for (k, v) in env ?? [:] { e[k] = v }
        p.environment = e
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        if (try? p.run()) != nil { p.waitUntilExit() }
    }
}

func name(_ s: UNAuthorizationStatus) -> String {
    switch s {
    case .authorized: return "authorized"
    case .denied: return "denied"
    case .provisional: return "provisional"
    case .notDetermined: return "notDetermined"
    default: return "other"
    }
}

func finish(_ text: String, _ code: Int32) -> Never { print(text); exit(code) }

func post(_ path: String) {
    guard let spec = readSpec(path) else { finish("bad spec", 2) }
    let center = UNUserNotificationCenter.current()
    func send() {
        var titles = Set(["Allow once", "Run"])
        if let a = spec.action, !a.isEmpty { titles.insert(a) }
        center.setNotificationCategories(Set(titles.map {
            UNNotificationCategory(identifier: "a." + $0, actions: [UNNotificationAction(identifier: "act", title: $0, options: [])],
                                   intentIdentifiers: [], options: [])
        }))
        let c = UNMutableNotificationContent()
        c.title = spec.title ?? ""
        c.subtitle = spec.subtitle ?? ""
        c.body = spec.message
        if spec.sound == true { c.sound = .default }
        if let a = spec.action, !a.isEmpty { c.categoryIdentifier = "a." + a }
        if let g = spec.group { c.threadIdentifier = g }
        c.userInfo = ["spec": path]
        center.add(UNNotificationRequest(identifier: spec.group ?? UUID().uuidString, content: c, trigger: nil)) { err in
            if let err = err { finish("error: \(err.localizedDescription)", 5) }
            finish("sent", 0)
        }
    }
    center.getNotificationSettings { s in
        switch s.authorizationStatus {
        case .authorized, .provisional: send()
        case .notDetermined:      // first use: macOS asks the owner; this waits for the answer (see the timer below)
            center.requestAuthorization(options: [.alert, .sound]) { ok, _ in if ok { send() } else { finish("denied", 3) } }
        default: finish("denied", 3)
        }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { finish("no answer", 4) }
    RunLoop.main.run()
}

final class Clicked: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { UNUserNotificationCenter.current().delegate = self }
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { NSApp.terminate(nil) }      // started for nothing: ends
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let spec = readSpec(response.notification.request.content.userInfo["spec"] as? String)
        let what = response.actionIdentifier
        DispatchQueue.global().async {
            if what == "act" { runSteps(spec?.act, spec?.env) }
            else if what == UNNotificationDefaultActionIdentifier { runSteps(spec?.click, spec?.env) }
            DispatchQueue.main.async { completionHandler(); NSApp.terminate(nil) }
        }
    }
}

@main
enum Main {
    static func main() {
        let a = CommandLine.arguments
        if a.count >= 3 && a[1] == "post" { post(a[2]) }
        if a.count >= 2 && a[1] == "status" {
            UNUserNotificationCenter.current().getNotificationSettings { s in finish(name(s.authorizationStatus), 0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { finish("no answer", 4) }
            RunLoop.main.run()
        }
        let app = NSApplication.shared            // started by macOS: a banner of this app was clicked
        let delegate = Clicked()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
