import Foundation

/// A route is pinned to one receiver session, including throughout a volume gesture.
struct CastRoute: Equatable {
    let key: String
    let level: Int

    init?(_ line: String) {
        let fields = line.split(separator: " ")
        guard fields.count == 3, fields[0] == "cast", fields[1].count == 16,
              fields[1].allSatisfy(\.isHexDigit), let value = Int(fields[2]), (0...100).contains(value)
        else { return nil }
        key = String(fields[1])
        level = value
    }

    static func command(for kind: Kind) -> String? {
        switch kind {
        case .play: return "toggle"
        case .next: return "next"
        case .previous: return "previous"
        default: return nil
        }
    }
}

/// Optional local PyChromecast worker. No discovery or process before explicit setup.
final class CastRemote {
    private let lock = NSLock()
    private let commands = DispatchQueue(label: "local.triki.dial.cast")
    private var worker: Process?
    private var input: FileHandle?
    private var current: CastRoute?
    private var lastUpdate = 0.0
    var notice: ((String) -> Void)?
    var route: CastRoute? {
        lock.withLock {
            ProcessInfo.processInfo.systemUptime - lastUpdate < 7 ? current : nil
        }
    }

    func start() {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Triki Dial/Cast")
        let python = folder.appendingPathComponent("cast-env/bin/python3")
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("receiver.uuid").path),
              FileManager.default.isExecutableFile(atPath: python.path),
              let script = Bundle.main.url(forResource: "cast_remote", withExtension: "py")
        else { return }
        let process = Process(), requests = Pipe(), events = Pipe()
        process.executableURL = python
        process.arguments = ["-I", "-u", script.path, "--worker"]
        process.standardInput = requests
        process.standardOutput = events
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }
        worker = process
        input = requests.fileHandleForWriting
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var buffer = Data()
            let reader = events.fileHandleForReading
            while true {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 10) {
                    self?.receive(String(decoding: buffer[..<end], as: UTF8.self))
                    buffer.removeSubrange(...end)
                }
                if buffer.count > 4096 { break }
            }
            self?.receive("local")
        }
    }

    private func receive(_ line: String) {
        if line.hasPrefix("notice ") {
            let message = String(line.dropFirst(7))
            DispatchQueue.main.async { [weak self] in self?.notice?(message) }
            return
        }
        lock.withLock {
            current = CastRoute(line)
            lastUpdate = ProcessInfo.processInfo.systemUptime
        }
    }

    func stop() {
        receive("local")
        try? input?.close()
        if worker?.isRunning == true { worker?.terminate() }
    }

    func send(_ op: String, on target: CastRoute) -> Bool {
        guard route?.key == target.key else { return false }
        commands.async { [weak self] in
            guard let self, self.route?.key == target.key else { return }
            do { try self.input?.write(contentsOf: Data("\(target.key) \(op)\n".utf8)) }
            catch { self.receive("local") }
        }
        return true
    }
}
