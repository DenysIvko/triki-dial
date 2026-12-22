import AppKit
import ServiceManagement

final class AppOptions: ObservableObject {
    @Published var login = false
    @Published var loginNote = ""
    @Published var updateNote = ""
    @Published var newer = false
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.2"
    private let releases = URL(string: "https://github.com/DenysIvko/triki-dial/releases/latest")!

    func start() {
        let defaults = UserDefaults.standard
        if Bundle.main.bundleIdentifier != "local.triki.dial.lab", !defaults.bool(forKey: "offeredLogin"),
            SMAppService.mainApp.status != .enabled,
            SMAppService.mainApp.status != .requiresApproval,
            !Bundle.main.bundlePath.hasPrefix("/Volumes/")
        {
            setLogin(true)
            defaults.set(true, forKey: "offeredLogin")
        } else {
            refresh()
        }
        if defaults.object(forKey: "dailyChecks") as? Bool ?? true {
            checkIfDue()
        }
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            if UserDefaults.standard.object(forKey: "dailyChecks") as? Bool ?? true { self?.checkIfDue() }
        }
    }

    private func checkIfDue() {
        guard Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "lastCheck") >= 86400 else {
            return
        }
        check(silent: true)
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        login = status == .enabled
        loginNote = status == .requiresApproval ? "Approve in System Settings > Login Items" : ""
        trace("Login item enabled: \(login) status: \(status.rawValue)")
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refresh()
        } catch {
            refresh()
            if !login && enabled { loginNote = "Check System Settings > Login Items" }
            trace(error.localizedDescription)
        }
    }

    static func isNewer(_ tag: String, than current: String) -> Bool {
        guard tag.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else {
            return false
        }
        return String(tag.dropFirst()).compare(current, options: .numeric) == .orderedDescending
    }

    func download() { NSWorkspace.shared.open(releases) }

    func check(silent: Bool = false) {
        if !silent { updateNote = "Checking GitHub..." }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastCheck")
        let url = URL(string: "https://api.github.com/repos/DenysIvko/triki-dial/releases/latest")!
        URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let tag = json?["tag_name"] as? String
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == 200, let tag else {
                    if !silent {
                        self.updateNote = status == 404 ? "No releases published yet" : "Cannot reach GitHub"
                    }
                    return
                }
                self.newer = Self.isNewer(tag, than: self.version)
                self.updateNote = self.newer ? "Update available · \(tag)" : "Up to date"
            }
        }.resume()
    }
}
