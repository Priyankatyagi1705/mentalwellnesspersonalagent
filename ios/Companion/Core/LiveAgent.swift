import Foundation

enum AgentFailure: LocalizedError {
    /// Could not reach the agent at all, or it is down.
    case unreachable
    /// Still working on this person's last request.
    case busy
    /// The agent answered with a problem of its own.
    case said(String)

    var errorDescription: String? {
        switch self {
        case .unreachable: "I can't reach my thinking part right now. Check your connection and try again."
        case .busy: "I'm still finishing the last thing. Try again in a moment."
        case .said(let text): text
        }
    }
}

/// Where the agent lives. Written by the server's setup into Secrets.local.json, which is never committed.
struct AgentAddress: Sendable {
    var base: URL
    var key: String

    static func fromBundle(_ bundle: Bundle = .main) -> AgentAddress? {
        guard let url = bundle.url(forResource: "Secrets.local", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func first(_ names: [String]) -> String? {
            let wanted = Set(names)
            return json.first { wanted.contains($0.key.lowercased().replacingOccurrences(of: "_", with: "")) }?.value as? String
        }
        guard let base = first(["baseurl", "url", "base", "companionurl"]), let link = URL(string: base), link.host != nil,
              let key = first(["key", "apikey", "companionkey", "xcompanionkey"]), !key.isEmpty else { return nil }
        return AgentAddress(base: link, key: key)
    }
}

/// Talks to the agent on its Fly.io Sprite.
final class LiveAgent: AgentClient, @unchecked Sendable {
    private let address: AgentAddress
    private let session: URLSession
    private let lock = NSLock()
    private var _sessionId: String?
    private var _location: (lat: Double, lon: Double)?

    init(_ address: AgentAddress) {
        self.address = address
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 25
        c.timeoutIntervalForResource = 300
        c.urlCache = nil
        session = URLSession(configuration: c)
    }

    var sessionId: String? {
        get { lock.withLock { _sessionId } }
        set { lock.withLock { _sessionId = newValue } }
    }
    /// Rounded to about 100 m before it leaves the phone.
    func setLocation(lat: Double, lon: Double) {
        lock.withLock { _location = ((lat * 1000).rounded() / 1000, (lon * 1000).rounded() / 1000) }
    }

    // MARK: Calls

    func health() async throws -> Health { try await call("GET", "/healthz", timeout: 10) }

    func activity() async throws -> [Deed] {
        struct Log: Decodable { var events: [Deed] }
        let log: Log = try await call("GET", "/v1/trace", timeout: 10)
        return log.events
    }

    func startSession(name: String, topic: String, now: Date) async throws {
        struct Reply: Decodable { var sessionId: String }
        var body: [String: Any] = ["name": name, "topic": topic, "timezone": TimeZone.current.identifier, "now": Week.iso(now)]
        if let l = lock.withLock({ _location }) { body["lat"] = l.lat; body["lon"] = l.lon }
        let r: Reply = try await call("POST", "/v1/session", body: body)
        sessionId = r.sessionId
    }
    func send(_ signals: Signals) async throws {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder.companion.encode(signals))
        try await run("POST", "/v1/signals", body: ["sessionId": try id(), "signals": object], timeout: 40)
    }
    func understand() -> AsyncThrowingStream<AgentEvent, Error> { stream("/v1/understand") { [:] } }
    func feedback(insightId: String, right: Bool, text: String?) -> AsyncThrowingStream<AgentEvent, Error> {
        stream("/v1/insight/feedback") {
            var b: [String: Any] = ["insightId": insightId, "verdict": right ? "right" : "notQuite"]
            if let text { b["text"] = text }
            return b
        }
    }
    func makePlan() -> AsyncThrowingStream<AgentEvent, Error> { stream("/v1/plan") { [:] } }
    func latestPlan() async throws -> LatestPlan { try await call("GET", "/v1/plan/latest", query: ["sessionId": try id()]) }
    func choose(planId: String, picked: [String], space: Bool) async throws {
        try await run("POST", "/v1/plan/choose", body: ["sessionId": try id(), "planId": planId, "picked": picked, "space": space])
    }
    func sendMessage(planId: String, text: String) async throws -> SendResult {
        try await call("POST", "/v1/plan/message", body: ["sessionId": try id(), "planId": planId, "approved": true, "text": text], timeout: 40, retry: false)
    }
    func checkin(planId: String, feeling: String) async throws -> [Memory] {
        struct Reply: Decodable { var learned: [Memory] }
        let r: Reply = try await call("POST", "/v1/checkin", body: ["sessionId": try id(), "planId": planId, "feeling": feeling], timeout: 60, retry: false)
        return r.learned
    }
    func talk(audio: Data?, text: String?, context: String) -> AsyncThrowingStream<AgentEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var r = try request("POST", "/v1/talk", query: ["sessionId": try id(), "context": context], timeout: 60)
                    if let audio {
                        r.setValue("audio/mp4", forHTTPHeaderField: "Content-Type"); r.httpBody = audio
                    } else {
                        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        r.httpBody = try JSONSerialization.data(withJSONObject: ["text": text ?? ""])
                    }
                    try await pump(r, into: continuation)
                    continuation.finish()
                } catch { continuation.finish(throwing: Self.plain(error)) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    func audio(_ url: String) async throws -> Data {
        guard let link = URL(string: url, relativeTo: address.base) else { throw AgentFailure.said("I couldn't find that recording.") }
        var r = URLRequest(url: link, timeoutInterval: 20)
        // The key only ever goes to our own agent.
        if link.host == address.base.host { r.setValue(address.key, forHTTPHeaderField: "X-Companion-Key") }
        return try await data(r, retry: true)
    }
    func keepsake(planId: String) async throws -> Keepsake {
        try await call("POST", "/v1/keepsake", body: ["sessionId": try id(), "planId": planId], timeout: 60, retry: false)
    }
    func memories() async throws -> [Memory] {
        struct Reply: Decodable { var memories: [Memory] }
        let r: Reply = try await call("GET", "/v1/memory", query: ["sessionId": try id()])
        return r.memories
    }
    func forget(_ memoryId: String) async throws {
        try await run("DELETE", "/v1/memory/" + escaped(memoryId), query: ["sessionId": try id()])
    }
    func forgetEverything() async throws {
        guard let sessionId else { return }
        try await run("DELETE", "/v1/session/" + escaped(sessionId), timeout: 40)
        self.sessionId = nil
    }

    // MARK: Plumbing

    private func id() throws -> String {
        guard let sessionId else { throw AgentFailure.unreachable }
        return sessionId
    }
    private func escaped(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_."))) ?? s
    }
    private func request(_ method: String, _ path: String, query: [String: String] = [:], timeout: TimeInterval) throws -> URLRequest {
        guard var c = URLComponents(url: address.base, resolvingAgainstBaseURL: false) else { throw AgentFailure.unreachable }
        c.percentEncodedPath = (c.path.hasSuffix("/") ? String(c.path.dropLast()) : c.path) + path
        if !query.isEmpty { c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = c.url else { throw AgentFailure.unreachable }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = method
        if path != "/healthz" { r.setValue(address.key, forHTTPHeaderField: "X-Companion-Key") }
        return r
    }
    private func call<T: Decodable>(_ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil,
                                    timeout: TimeInterval = 20, retry: Bool = true) async throws -> T {
        do { return try JSONDecoder.companion.decode(T.self, from: try await run(method, path, query: query, body: body, timeout: timeout, retry: retry)) }
        catch is DecodingError { throw AgentFailure.said("I got an answer I couldn't read. Try again in a moment.") }
    }
    @discardableResult
    private func run(_ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil,
                     timeout: TimeInterval = 20, retry: Bool = true) async throws -> Data {
        var r = try request(method, path, query: query, timeout: timeout)
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return try await data(r, retry: retry)
    }
    /// `retry` is for calls that are safe to repeat. A sleeping Sprite can miss the first knock.
    private func data(_ r: URLRequest, retry: Bool) async throws -> Data {
        do {
            let (d, response) = try await session.data(for: r)
            try Self.check(response, d)
            return d
        } catch {
            let e = Self.plain(error)
            guard case AgentFailure.unreachable = e, !Task.isCancelled else { throw e }
            // Even an unrepeatable call may be tried again when it never left the phone.
            guard retry || Self.neverSent(error) else { throw e }
            try await Task.sleep(for: .seconds(1.5))
            do {
                let (d, response) = try await session.data(for: r)
                try Self.check(response, d)
                return d
            } catch { throw Self.plain(error) }
        }
    }
    private func stream(_ path: String, _ body: @escaping @Sendable () throws -> [String: Any]) -> AsyncThrowingStream<AgentEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var b = try body(); b["sessionId"] = try id()
                    // Quiet time between events, not the whole answer.
                    var r = try request("POST", path, timeout: 90)
                    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    r.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
                    r.httpBody = try JSONSerialization.data(withJSONObject: b)
                    try await pump(r, into: continuation)
                    continuation.finish()
                } catch { continuation.finish(throwing: Self.plain(error)) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    private func pump(_ r: URLRequest, into c: AsyncThrowingStream<AgentEvent, Error>.Continuation) async throws {
        var attempt = 0, waits = 0
        while true {
            var received = false
            do {
                let (bytes, response) = try await session.bytes(for: r)
                try Self.check(response, nil)
                for try await line in bytes.lines {
                    guard let event = NDJSON.event(line) else { continue }
                    received = true
                    c.yield(event)
                    if event.type == "done" { return }
                }
                if !received { throw AgentFailure.unreachable }
                return
            } catch AgentFailure.busy where waits < 30 {
                // It does one thing at a time for each person. Wait for its turn.
                waits += 1
                try await Task.sleep(for: .seconds(1))
            } catch {
                attempt += 1
                guard attempt == 1, !received, !Task.isCancelled, case AgentFailure.unreachable = Self.plain(error) else { throw error }
                try await Task.sleep(for: .seconds(1.5))
            }
        }
    }
    private static func check(_ response: URLResponse, _ body: Data?) throws {
        guard let http = response as? HTTPURLResponse else { throw AgentFailure.unreachable }
        switch http.statusCode {
        case 200 ..< 300: return
        case 401, 403, 404, 502, 503, 504: throw AgentFailure.unreachable
        case 409: throw AgentFailure.busy
        case 429: throw AgentFailure.said("I need a short breather. Try again in a minute.")
        default: throw AgentFailure.said("Something went wrong on my side. Try again in a moment.")
        }
    }
    private static func plain(_ error: Error) -> Error {
        if error is AgentFailure || error is CancellationError { return error }
        if let u = error as? URLError { return u.code == .cancelled ? CancellationError() : AgentFailure.unreachable }
        return error
    }
    private static func neverSent(_ error: Error) -> Bool {
        guard let u = error as? URLError else { return false }
        return [.cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet].contains(u.code)
    }
}

enum NDJSON {
    /// Lines we can't read are skipped, so a newer agent can add event types.
    static func event(_ line: String) -> AgentEvent? {
        guard !line.isEmpty else { return nil }
        return try? JSONDecoder.companion.decode(AgentEvent.self, from: Data(line.utf8))
    }
}
