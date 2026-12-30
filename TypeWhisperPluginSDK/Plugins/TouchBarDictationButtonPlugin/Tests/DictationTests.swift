import Foundation

// Compile with Dictation.swift as a standalone Swift 6 test executable.
private actor Server {
    var replies: [Int]
    private var commands: [LocalServer.Command] = []

    private let stopDelay: Duration
    init(_ replies: [Int], stopDelay: Duration = .zero) {
        self.replies = replies
        self.stopDelay = stopDelay
    }

    func respond(_ server: LocalServer, _ command: LocalServer.Command) async throws -> Int {
        let request = try server.request(command)
        precondition(request.url?.absoluteString == "http://127.0.0.1:8978/v1/dictation/" + command.rawValue)
        precondition(request.httpMethod == "POST")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token")
        commands.append(command)
        let reply = replies.removeFirst()
        if command == .stop { try await Task.sleep(for: stopDelay) }
        return reply
    }

    func verify(_ expected: [LocalServer.Command]) {
        precondition(replies.isEmpty && commands == expected)
    }

    nonisolated func client() -> DictationAPI {
        DictationAPI(discover: { LocalServer(port: 8978, token: "fixture-token") }) { server, command in
            try await self.respond(server, command)
        }
    }
}

@main
@MainActor
struct DictationTests {
    static func wait(_ dictation: Dictation, for phase: Dictation.Phase) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while dictation.phase != phase {
            precondition(ContinuousClock.now < deadline, "Expected \(phase), got \(dictation.phase)")
            await Task.yield()
        }
    }

    static func main() async {
        let indicators = Dictation.Phase.allCases.map { $0.indicator }
        precondition(Set(indicators) == Set(Dictation.Indicator.allCases))
        precondition(Dictation.Indicator.allCases.count == 4)
        precondition(Dictation.Phase.idle.indicator == .ready)
        precondition(Dictation.Phase.recording.indicator == .recording)
        precondition(Dictation.Phase.stopFailed.indicator == .recording)
        for phase in [Dictation.Phase.stopping, .queued, .starting] {
            precondition(phase.indicator.symbol == "ellipsis.circle")
        }
        for phase in [Dictation.Phase.offline, .busy, .startFailed] {
            precondition(phase.indicator == .error)
        }
        let suite = "TouchBarDictationButtonTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let toggles = Server([200, 200, 200, 200, 200, 200])
        let tap = Dictation(api: toggles.client(), defaults: defaults)
        precondition(tap.mode == .toggle)
        tap.press()
        tap.releaseButton()
        await wait(tap, for: .recording)
        tap.setMode(.hold)
        precondition(tap.mode == .toggle)
        tap.press()
        tap.releaseButton()
        await wait(tap, for: .idle)

        // Both taps can arrive before the first response.
        tap.press()
        tap.releaseButton()
        tap.press()
        tap.releaseButton()
        await wait(tap, for: .idle)

        // Settings, disable, sleep and the safety timer always stop either mode.
        tap.press()
        await wait(tap, for: .recording)
        tap.stop()
        await wait(tap, for: .idle)
        await toggles.verify([.start, .stop, .start, .stop, .start, .stop])

        // Queue before the stop reply. Explicit busy responses are retried serially.
        let rapidServer = Server([200, 202, 409, 409, 200, 200], stopDelay: .milliseconds(50))
        let rapid = Dictation(api: rapidServer.client(), defaults: defaults)
        var visible: [Dictation.Indicator] = [.ready]
        rapid.onChange = { phase in
            if visible.last != phase.indicator { visible.append(phase.indicator) }
        }
        rapid.press()
        await wait(rapid, for: .recording)
        let stopped = ContinuousClock.now
        rapid.press()
        rapid.press()
        precondition(rapid.phase == .queued)
        await wait(rapid, for: .recording)
        precondition(stopped.duration(to: .now) >= .milliseconds(1050))
        rapid.stop()
        await wait(rapid, for: .idle)
        precondition(visible == [.ready, .processing, .recording, .processing, .recording, .processing, .ready])
        print("PASS — four icons, single processing indicator during a queued restart and retries")
        await rapidServer.verify([.start, .stop, .start, .start, .start, .stop])

        // Quick start-stop-start, then cancel while the original request is in flight.
        let cancelServer = Server([200, 200, 200, 200, 409])
        let cancel = Dictation(api: cancelServer.client(), defaults: defaults,
                               cooldown: .milliseconds(40), retryInterval: .milliseconds(80))
        cancel.press()
        cancel.press()
        cancel.press()
        precondition(cancel.phase == .queued)
        cancel.press()
        await wait(cancel, for: .idle)
        cancel.press()
        await wait(cancel, for: .recording)
        cancel.press()
        await wait(cancel, for: .idle)
        cancel.press()
        await wait(cancel, for: .queued)
        cancel.cancelPendingRestart() // App switched during the retry.
        await wait(cancel, for: .idle)
        await cancelServer.verify([.start, .stop, .start, .stop, .start])

        // A failed stop never starts a second recording.
        let failure = Server([200, 500, 200])
        let failed = Dictation(api: failure.client(), defaults: defaults, cooldown: .zero)
        failed.press()
        await wait(failed, for: .recording)
        failed.press()
        failed.press()
        await wait(failed, for: .stopFailed)
        failed.press()
        await wait(failed, for: .idle)
        await failure.verify([.start, .stop, .stop])

        // Don't open the microphone long after the restart tap.
        let slowServer = Server([200, 200], stopDelay: .milliseconds(120))
        let slow = Dictation(api: slowServer.client(), defaults: defaults, cooldown: .zero,
                             restartWindow: .milliseconds(50))
        slow.press()
        await wait(slow, for: .recording)
        slow.press()
        slow.press()
        await wait(slow, for: .busy)
        await slowServer.verify([.start, .stop])

        tap.setMode(.hold)
        let holdServer = Server([200, 200])
        let hold = Dictation(api: holdServer.client(), defaults: defaults, cooldown: .milliseconds(150))
        hold.press()
        await wait(hold, for: .recording)
        hold.releaseButton()
        try? await Task.sleep(for: .milliseconds(20))
        hold.press()
        precondition(hold.phase == .queued)
        hold.releaseButton()
        await wait(hold, for: .idle)
        await holdServer.verify([.start, .stop])
        print("PASS — rapid restart, cooldown, busy retries, cancel, expiry, failed stop, hold release")
        let server = Server([200, 200, 201, 202, 409, 200, 503, 200, 401])
        let dictation = Dictation(api: server.client(), defaults: defaults)
        precondition(dictation.mode == .hold)
        dictation.press()
        dictation.press()
        await wait(dictation, for: .recording)
        dictation.releaseButton()
        dictation.releaseButton()
        await wait(dictation, for: .idle)

        // The finger lifts before the start response.
        dictation.press()
        dictation.releaseButton()
        await wait(dictation, for: .idle)

        // A busy server can belong to a different dictation. Never stop that one.
        dictation.press()
        dictation.releaseButton()
        await wait(dictation, for: .busy)

        dictation.press()
        await wait(dictation, for: .recording)
        dictation.releaseButton()
        await wait(dictation, for: .stopFailed)
        dictation.press()
        await wait(dictation, for: .idle)
        dictation.press()
        await wait(dictation, for: .startFailed)
        await server.verify([.start, .stop, .start, .stop, .start, .start, .stop, .stop, .start])

        let unavailable = Dictation(api: .init(discover: { throw URLError(.fileDoesNotExist) },
                                               post: { _, _ in fatalError("Server disabled") }), defaults: defaults)
        unavailable.press()
        precondition(unavailable.phase == .offline)
        print("PASS — toggle, fast double tap, settings stop, mode persistence, hold, duplicate input, early release, busy, retry, authorization, offline")
    }
}
