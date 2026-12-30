import Foundation
import Combine

struct LocalServer: Decodable, Equatable, Sendable {
    let port: UInt16
    let token: String

    static func discover() throws -> LocalServer {
        let file = URL.applicationSupportDirectory
            .appending(path: "TypeWhisper/api-discovery.json")
        let server = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        guard server.port > 0, !server.token.isEmpty,
              server.token.rangeOfCharacter(from: .newlines) == nil else {
            throw URLError(.badServerResponse)
        }
        return server
    }

    enum Command: String { case start, stop }

    func request(_ command: Command) throws -> URLRequest {
        guard let url = URL(string: "http://127.0.0.1:\(port)/v1/dictation/\(command.rawValue)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        return request
    }
}

private final class LocalOnly: NSObject, URLSessionTaskDelegate {
    // Never forward the local authorization header to a redirect target.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct DictationAPI: Sendable {
    let discover: @Sendable () throws -> LocalServer
    let post: @Sendable (LocalServer, LocalServer.Command) async throws -> Int

    static func live() -> Self {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = 6
        let session = URLSession(configuration: configuration)
        return Self(discover: LocalServer.discover) { server, command in
            let (_, response) = try await session.data(for: server.request(command), delegate: LocalOnly())
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return http.statusCode
        }
    }
}

@MainActor
final class Dictation: ObservableObject {
    enum Mode: String {
        case toggle, hold
    }

    enum Indicator: CaseIterable {
        case ready, recording, processing, error

        var symbol: String? {
            switch self {
            case .ready: nil
            case .recording: "stop.circle.fill"
            case .processing: "ellipsis.circle"
            case .error: "exclamationmark.triangle.fill"
            }
        }
    }

    enum Phase: Equatable, CaseIterable {
        case idle, starting, recording, stopping, queued, busy, offline, startFailed, stopFailed

        // Keep one visual throughout stop, queued restart and busy retries.
        var indicator: Indicator {
            switch self {
            case .idle: .ready
            case .recording, .stopFailed: .recording
            case .starting, .stopping, .queued: .processing
            case .offline, .busy, .startFailed: .error
            }
        }

        var isActive: Bool {
            switch self {
            case .starting, .recording, .stopping, .queued, .stopFailed: true
            default: false
            }
        }

        func message(for mode: Mode) -> String {
            switch self {
            case .idle:
                mode == .toggle
                    ? String(localized: "Tap the blue waveform to dictate. Tap the stop square to finish.")
                    : String(localized: "Hold the blue waveform to dictate. Release to finish.")
            case .starting: String(localized: "Starting dictation…")
            case .recording:
                mode == .toggle
                    ? String(localized: "Recording. Tap the stop square to finish.")
                    : String(localized: "Recording. Release to finish.")
            case .stopping: String(localized: "Finishing dictation…")
            case .queued:
                mode == .toggle
                    ? String(localized: "Restart queued. Wait for the stop square before speaking. Tap to cancel.")
                    : String(localized: "Restart queued. Wait for the stop square before speaking. Release to cancel.")
            case .busy: String(localized: "TypeWhisper is busy. Try again when it finishes.")
            case .offline: String(localized: "Turn on API Server in TypeWhisper → Settings → Advanced.")
            case .startFailed: String(localized: "Check TypeWhisper’s recording status and API Server.")
            case .stopFailed: String(localized: "TypeWhisper did not confirm the stop. Tap the square again to retry.")
            }
        }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var mode: Mode
    var onChange: ((Phase) -> Void)?
    private static let modeKey = "com.jakubadamus.touchbardictationbutton.buttonMode"
    private let defaults: UserDefaults
    private let api: DictationAPI
    private var server: LocalServer?
    private var watchdog: Task<Void, Never>?
    private var queuedAt: ContinuousClock.Instant?
    private var stoppedAt: ContinuousClock.Instant?
    private var restarting = false
    private let cooldown: Duration
    private let retryInterval: Duration
    private let restartWindow: Duration

    init(api: DictationAPI = .live(), defaults: UserDefaults = .standard,
         cooldown: Duration = .milliseconds(500), retryInterval: Duration = .milliseconds(250),
         restartWindow: Duration = .seconds(2)) {
        self.api = api
        self.defaults = defaults
        self.cooldown = cooldown
        self.retryInterval = retryInterval
        self.restartWindow = restartWindow
        mode = defaults.string(forKey: Self.modeKey).flatMap(Mode.init(rawValue:)) ?? .toggle
    }

    func setMode(_ selection: Mode) {
        guard !phase.isActive, mode != selection else { return }
        mode = selection
        defaults.set(selection.rawValue, forKey: Self.modeKey)
        onChange?(phase)
    }

    private func show(_ next: Phase) {
        phase = next
        onChange?(next)
    }

    func press() {
        switch phase {
        case .starting, .recording, .queued:
            if mode == .toggle { stop() }
        case .stopping:
            queuedAt = .now
            show(.queued)
        case .stopFailed:
            stop()
        default:
            start()
        }
    }

    private func start() {
        let now = ContinuousClock.now
        let wasQueued = queuedAt != nil
        let requested = queuedAt ?? now
        queuedAt = nil
        let deadline = requested.advanced(by: restartWindow)
        guard now < deadline else { show(.busy); return }
        guard let connection = try? api.discover() else { show(.offline); return }
        let retryUntil = stoppedAt.map { min(deadline, $0.advanced(by: restartWindow)) }
        restarting = wasQueued || (retryUntil.map { now < $0 } ?? false)
        show(.starting)
        Task {
            // A cancellation before the task runs can avoid reopening the mic entirely.
            if wasQueued, phase == .stopping {
                restarting = false
                show(.idle)
                return
            }
            let code = try? await api.post(connection, .start)
            restarting = false
            if let code, (200..<300).contains(code) {
                server = connection
                stoppedAt = nil
                // A stop or release during the request must still finish this session.
                guard phase == .starting else {
                    finish(connection)
                    return
                }
                show(.recording)
                watchdog = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(300)) } catch { return }
                    self?.stop()
                }
                return
            }
            // Only retry an explicit busy response shortly after our own stop.
            // A timeout may already have started the mic, so never replay it.
            if code == 409, let retryUntil, phase != .stopping,
               ContinuousClock.now.advanced(by: retryInterval) < retryUntil {
                queuedAt = queuedAt ?? requested
                show(.queued)
                try? await Task.sleep(for: retryInterval)
                resumeIfRequested(before: retryUntil)
            } else {
                queuedAt = nil
                show(code == 409 ? .busy : .startFailed)
            }
        }
    }

    func cancelPendingRestart() {
        if phase == .queued || (phase == .starting && restarting) { stop() }
    }

    func releaseButton() {
        if mode == .hold { stop() }
    }

    func stop() {
        queuedAt = nil
        switch phase {
        case .starting, .queued:
            // The one outstanding request or timer will finish the transition.
            show(.stopping)
        case .recording, .stopFailed:
            guard let server else { return }
            watchdog?.cancel()
            watchdog = nil
            show(.stopping)
            finish(server)
        default: break
        }
    }

    private func finish(_ connection: LocalServer) {
        Task {
            let code = try? await api.post(connection, .stop)
            guard let code, (200..<300).contains(code) || code == 409 else {
                queuedAt = nil
                show(.stopFailed)
                return
            }
            server = nil
            stoppedAt = code == 409 ? nil : .now
            try? await Task.sleep(for: cooldown)
            resumeIfRequested()
        }
    }

    private func resumeIfRequested(before deadline: ContinuousClock.Instant? = nil) {
        guard phase == .queued, queuedAt != nil else { show(.idle); return }
        if let deadline, .now >= deadline {
            queuedAt = nil
            show(.busy)
            return
        }
        start()
    }
}
