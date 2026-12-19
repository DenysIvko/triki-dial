import AppKit

struct SessionRow: Decodable, Equatable {
    let source: String
    let title: String
    let project: String
    let id: String
    let sessionId: String?
    let running: Bool
    let unread: Bool?
    let status: String?
    let activityAt: Double

    var state: String {
        if running { return "Running" }
        if status == "failed" { return "Failed" }
        if unread == true { return "Unread" }
        return status == "completed" ? "Done" : status == "interrupted" ? "Stopped" : "Idle"
    }
    var order: Int { running ? 0 : unread == true ? 1 : status == "failed" ? 2 : 3 }
    enum Route: Equatable {
        case open(String)
        case copy(String)
    }
    // The local service is a data source, never an arbitrary URL or command launcher.
    var route: Route? {
        let sid = sessionId ?? id
        let local = sid.hasPrefix("local_")
        let token = local ? String(sid.dropFirst(6)) : sid
        guard UUID(uuidString: token) != nil else { return nil }
        switch source {
        case "codex" where !local: return .open("codex://threads/" + token)
        case "claude": return .open(local ? "claude://epitaxy/" + sid : "claude://resume?session=" + token)
        case "antigravity" where !local: return .copy("agy --conversation " + token)
        default: return nil
        }
    }
    func activate() -> String? {
        switch route {
        case .open(let target):
            guard let url = URL(string: target), NSWorkspace.shared.open(url) else {
                return "Open the session's app first"
            }
            return nil
        case .copy(let cmd):
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.setString(cmd, forType: .string) ? nil : "Could not copy resume command"
        case nil: return "Unsupported session"
        }
    }
}

enum SessionFeed {
    struct Snapshot: Decodable {
        let schemaVersion: Int
        let service: String
        let sessions: [SessionRow]
        let favoriteSessions: [SessionRow]?
    }
    static func decode(_ data: Data) throws -> [SessionRow] {
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        guard snapshot.schemaVersion == 1, snapshot.service == "agent-sessions" else {
            throw URLError(.cannotParseResponse)
        }
        var seen = Set<String>()
        return (snapshot.sessions + (snapshot.favoriteSessions ?? [])).filter {
            $0.route != nil && seen.insert($0.id).inserted
        }
        .sorted { a, b in a.order == b.order ? a.activityAt > b.activityAt : a.order < b.order }
    }
    private final class LocalOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }
    static func read() async throws -> [SessionRow] {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 3
        config.httpShouldSetCookies = false
        let client = URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
        defer { client.invalidateAndCancel() }
        let (data, response) = try await client.data(from: URL(string: "http://127.0.0.1:4318/api/sessions")!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decode(data)
    }
}
