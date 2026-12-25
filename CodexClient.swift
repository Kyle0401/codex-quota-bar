import Foundation

/// Private standard I/O connection to the installed Codex CLI. This client sends
/// only initialize, initialized and account/rateLimits/read. No socket or login UI.
@MainActor
final class CodexClient {
    var onResult: ((Result<Quota, QuotaError>) -> Void)?
    var onChange: ((Quota) -> Void)?
    var onAccountChange: (() -> Void)?

    private var server: Process?
    private var output: FileHandle?
    private var input: FileHandle?
    private var buffer = Data()
    private var sequence = 1
    private var pending: Int?
    private var timeout: Timer?
    private var ready = false
    private var generation = 0

    private let binaryOverride: URL?
    init(executable: URL? = nil) { binaryOverride = executable }

    static func executable() -> URL? {
        let fs = FileManager.default
        let home = fs.homeDirectoryForCurrentUser.path
        let paths = [
            "\(home)/.local/bin/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "\(home)/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "\(home)/Applications/Codex.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex"
        ]
        return paths.first(where: fs.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
    }

    func read() {
        guard pending == nil else { return }
        do {
            if server?.isRunning != true {
                stop()
                try connect()
            }
            timeout = Timer.scheduledTimer(timeInterval: 18, target: self, selector: #selector(timedOut),
                                            userInfo: nil, repeats: false)
            if ready {
                try requestLimits()
            } else {
                pending = 1
                try send(["id": 1, "method": "initialize", "params":
                    ["clientInfo": ["name": "quota_bar", "title": "QuotaBar", "version": "1.2.2"]]])
            }
        } catch let error as QuotaError {
            fail(error)
        } catch {
            fail(.failedToStart)
        }
    }

    private func connect() throws {
        guard let binary = binaryOverride ?? Self.executable() else { throw QuotaError.missingCLI }
        let process = Process()
        process.executableURL = binary
        process.arguments = ["app-server", "--stdio"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        process.environment = env
        let stdinPipe = Pipe(), stdoutPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        server = process
        input = stdinPipe.fileHandleForWriting
        output = stdoutPipe.fileHandleForReading
        let epoch = generation
        output?.readabilityHandler = { [weak self] file in
            let chunk = file.availableData
            if chunk.isEmpty { file.readabilityHandler = nil }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == epoch else { return }
                if chunk.isEmpty {
                    self.fail(.reconnect)
                } else {
                    self.receive(chunk)
                }
            }
        }
    }

    private func send(_ body: [String: Any]) throws {
        guard let input else { throw QuotaError.reconnect }
        var bytes = try JSONSerialization.data(withJSONObject: body)
        bytes.append(0x0a)
        try input.write(contentsOf: bytes)
    }

    private func requestLimits() throws {
        sequence += 1
        pending = sequence
        try send(["id": sequence, "method": "account/rateLimits/read"])
    }

    private func receive(_ chunk: Data) {
        buffer.append(chunk)
        while let end = buffer.firstIndex(of: 0x0a) {
            let line = Data(buffer[..<end])
            buffer.removeSubrange(buffer.startIndex...end)
            if !line.isEmpty { handle(line) }
        }
        if buffer.count > 2_097_152 { fail(.reconnect) }
    }

    private struct Message: Decodable {
        struct Failure: Decodable { let message: String }
        let id: Int?
        let result: Quota?
        let error: Failure?
        let method: String?
        let params: NotificationParams?
        struct NotificationParams: Decodable {
            private enum Keys: CodingKey { case reason }
            let reason: String?
            let limits: Quota
            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: Keys.self)
                reason = try values.decodeIfPresent(String.self, forKey: .reason)
                limits = try Quota(from: decoder)
            }
        }
    }

    private func handle(_ line: Data) {
        guard let message = try? JSONDecoder().decode(Message.self, from: line) else { return }
        if let method = message.method {
            switch method {
            case "account/rateLimits/updated":
                if let value = message.params?.limits, value.hasUsage { onChange?(value) }
            case "account/updated":
                // Codex announces initial routing discovery for the SAME owner,
                // usually a second after the first read. It is not a sign-in.
                guard ready, message.params?.reason != "workspaceRoutingReady" else { return }
                finishRead()
                onAccountChange?()
            default: break
            }
            return
        }
        guard let id = message.id, id == pending else { return }
        if let error = message.error {
            fail(.fromRPC(error.message))
        } else if id == 1 {
            do {
                try send(["method": "initialized"])
                ready = true
                try requestLimits()
            } catch {
                fail(.reconnect)
            }
        } else {
            finishRead()
            guard let usage = message.result, usage.hasUsage else {
                onResult?(.failure(.noWindows))
                return
            }
            onResult?(.success(usage))
        }
    }

    @objc private func timedOut() { fail(.timeout) }

    private func finishRead() {
        timeout?.invalidate()
        timeout = nil
        pending = nil
    }

    private func fail(_ error: QuotaError) {
        stop()
        onResult?(.failure(error))
    }

    func stop() {
        generation += 1
        finishRead()
        ready = false
        buffer.removeAll()
        output?.readabilityHandler = nil
        try? input?.close()
        input = nil
        output = nil
        // Only terminate the child this instance launched.
        if let child = server, child.isRunning { child.terminate() }
        server = nil
    }
}
