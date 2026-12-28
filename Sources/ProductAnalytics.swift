import AppKit
import Foundation

// Fixed, coarse product events only. No action names, targets, sensor data or personal profiles.
final class ProductAnalytics {
    enum Event: String { case appOpened = "app_opened", firstOpen = "first_open", settingsOpened = "settings_opened", connected = "controller_connected", disconnected = "controller_disconnected", wheelOpened = "wheel_opened", actionResult = "action_result" }
    enum Trigger: String { case wheel, doubleClick = "double_click", strongClick = "strong_click" }
    enum Result: String { case accepted, failed }
    static let shared = ProductAnalytics()
    private let defaults = UserDefaults.standard
    private let key = Bundle.main.url(forResource: "posthog-project-token", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()
    private var tasks: [UUID: URLSessionDataTask] = [:]
    private var offeringConsent = false
    var configured: Bool { key.hasPrefix("phc_") }
    var enabled: Bool { Self.canCapture(configured: configured, prompted: defaults.bool(forKey: "productAnalyticsPrompted"), enabled: defaults.bool(forKey: "productAnalyticsEnabled")) }
    var needsConsent: Bool { configured && !defaults.bool(forKey: "productAnalyticsPrompted") }

    static func canCapture(configured: Bool, prompted: Bool, enabled: Bool) -> Bool {
        configured && prompted && enabled
    }

    func offerConsent(in window: NSWindow) {
        guard needsConsent, !offeringConsent else { return }
        offeringConsent = true
        let prompt = NSAlert()
        prompt.messageText = "Help improve Triki Dial?"
        prompt.informativeText = "Help us understand how Triki is used. If you choose Share statistics, app activity, version, OS and a random installation ID are sent to PostHog EU. No paths, URLs, keystrokes or controller addresses. This is optional; Triki works without it, and you can turn it off anytime in App settings."
        let share = prompt.addButton(withTitle: "Share statistics")
        share.keyEquivalent = "" // Consent must be an explicit action, not an accidental Return.
        prompt.addButton(withTitle: "Don’t share").keyEquivalent = "\u{1b}"
        prompt.beginSheetModal(for: window) { response in
            self.offeringConsent = false
            self.setEnabled(response == .alertFirstButtonReturn)
        }
    }

    func setEnabled(_ value: Bool) {
        let wasEnabled = enabled
        defaults.set(true, forKey: "productAnalyticsPrompted")
        defaults.set(value && configured, forKey: "productAnalyticsEnabled")
        if enabled { if !wasEnabled { capture(.appOpened) } }
        else { tasks.values.forEach { $0.cancel() }; tasks.removeAll() }
    }

    static func properties(version: String, kind: Kind? = nil, trigger: Trigger? = nil, result: Result? = nil) -> [String: Any] {
        var p: [String: Any] = ["product": "triki_dial", "platform": "macos", "app_version": version, "$process_person_profile": false, "$geoip_disable": true, "$ip": "0.0.0.0"]
        if let kind {
            switch kind {
            case .file: p["action_kind"] = "file"
            case .web: p["action_kind"] = "website"
            case .key: p["action_kind"] = "keystroke"
            case .volume: p["action_kind"] = "volume"
            case .play: p["action_kind"] = "play_pause"
            case .shortcut: p["action_kind"] = "apple_shortcut"
            }
        }
        if let trigger { p["trigger"] = trigger.rawValue }
        if let result { p["result"] = result.rawValue }
        return p
    }

    func capture(_ event: Event, kind: Kind? = nil, trigger: Trigger? = nil, result: Result? = nil) {
        guard enabled, tasks.count < 8 else { return }
        let existingID = defaults.string(forKey: "productAnalyticsID").flatMap(UUID.init(uuidString:))?.uuidString
        let id = existingID ?? UUID().uuidString
        defaults.set(id, forKey: "productAnalyticsID")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        let payload: [String: Any] = ["api_key": key, "distinct_id": id, "event": "triki_" + event.rawValue,
            "properties": Self.properties(version: version, kind: kind, trigger: trigger, result: result)]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        var request = URLRequest(url: URL(string: "https://eu.i.posthog.com/i/v0/e/")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        let requestID = UUID()
        let task = session.dataTask(with: request) { [weak self] _, _, _ in
            DispatchQueue.main.async { self?.tasks.removeValue(forKey: requestID) }
        }
        tasks[requestID] = task
        task.resume()
        if existingID == nil && event != .firstOpen { capture(.firstOpen) }
    }
}
