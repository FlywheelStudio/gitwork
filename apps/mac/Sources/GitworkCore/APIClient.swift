import Foundation

/// An `/api/v1` error: `{ error: { code, message, ...data } }` (packages/server/src/api/router.ts).
public struct APIError: Error, Sendable, Equatable, CustomStringConvertible {
    public var status: Int
    public var code: String
    public var message: String
    /// The whole error object, for codes that carry data (`doc_conflict`).
    public var body: Data

    public var description: String { message }

    public static func offline(_ error: Error) -> APIError {
        APIError(status: 0, code: "offline", message: "Can't reach the server. \(error.localizedDescription)", body: Data())
    }

    public var isOffline: Bool { status == 0 }
    public var isUnauthenticated: Bool { status == 401 }
}

/// Talks to one Gitwork server. Sends the bearer token from sign-in; never cookies.
public final class APIClient: Sendable {
    public let server: URL
    public let token: String?
    private let session: URLSession

    public init(server: URL, token: String?, session: URLSession? = nil) {
        self.server = server
        self.token = token
        self.session = session ?? APIClient.makeSession()
    }

    public static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        // The app keeps its own cache (CacheStore); URLCache would only duplicate it.
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }

    public func with(token: String?) -> APIClient { APIClient(server: server, token: token, session: session) }

    private func url(_ path: String, query: [String: String] = [:]) -> URL {
        var c = URLComponents(url: server, resolvingAgainstBaseURL: false)!
        c.path = (c.path.hasSuffix("/") ? String(c.path.dropLast()) : c.path) + path
        if !query.isEmpty { c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return c.url!
    }

    private func request(_ method: String, _ path: String, query: [String: String] = [:], json: (any Encodable)? = nil, headers: [String: String] = [:]) throws -> URLRequest {
        var r = URLRequest(url: url(path, query: query))
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "accept")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "authorization") }
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        if let json {
            r.setValue("application/json", forHTTPHeaderField: "content-type")
            r.httpBody = try JSONEncoder().encode(json)
        }
        return r
    }

    private func send(_ r: URLRequest) async throws(APIError) -> (Data, HTTPURLResponse) {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: r)
        } catch {
            throw APIError.offline(error)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError(status: 0, code: "offline", message: "No response.", body: Data()) }
        if http.statusCode >= 400 { throw Self.failure(data, http) }
        return (data, http)
    }

    static func failure(_ data: Data, _ http: HTTPURLResponse) -> APIError {
        struct Wrapper: Decodable { struct E: Decodable { var code: String?; var message: String? }; var error: E? }
        struct AuthError: Decodable { var code: String?; var message: String? }
        let wrapped = try? JSONDecoder().decode(Wrapper.self, from: data)
        // Better Auth's own routes answer `{ code, message }` without the wrapper.
        let auth = try? JSONDecoder().decode(AuthError.self, from: data)
        var body = data
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let inner = obj["error"] as? [String: Any],
           let innerData = try? JSONSerialization.data(withJSONObject: inner) {
            body = innerData
        }
        return APIError(
            status: http.statusCode,
            code: wrapped?.error?.code ?? auth?.code ?? "http_\(http.statusCode)",
            message: wrapped?.error?.message ?? auth?.message ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode),
            body: body)
    }

    public func call<T: Decodable & Sendable>(_ method: String, _ path: String, query: [String: String] = [:], json: (any Encodable)? = nil, as: T.Type) async throws(APIError) -> T {
        let r: URLRequest
        do { r = try request(method, "/api/v1" + path, query: query, json: json) } catch { throw APIError(status: 0, code: "encode", message: "\(error)", body: Data()) }
        let (data, _) = try await send(r)
        do {
            return try Self.decode(T.self, data)
        } catch {
            throw APIError(status: 200, code: "decode", message: "The server sent something this app does not understand. Update the app.", body: data)
        }
    }

    public func call(_ method: String, _ path: String, query: [String: String] = [:], json: (any Encodable)? = nil) async throws(APIError) {
        let r: URLRequest
        do { r = try request(method, "/api/v1" + path, query: query, json: json) } catch { throw APIError(status: 0, code: "encode", message: "\(error)", body: Data()) }
        _ = try await send(r)
    }

    /// Decoding off the main thread: callers await this from any context.
    public static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }

    // MARK: Sign-in (Better Auth email OTP, decision 005)

    public func sendCode(email: String) async throws(APIError) {
        struct Body: Encodable { var email: String; var type = "sign-in" }
        let r: URLRequest
        do { r = try request("POST", "/api/auth/email-otp/send-verification-otp", json: Body(email: email)) } catch { throw APIError.offline(error) }
        _ = try await send(r)
    }

    /// Signs in with the emailed code. Returns the bearer token (the `set-auth-token` header).
    public func verify(email: String, code: String) async throws(APIError) -> String {
        struct Body: Encodable { var email: String; var otp: String }
        let r: URLRequest
        do { r = try request("POST", "/api/auth/sign-in/email-otp", json: Body(email: email, otp: code)) } catch { throw APIError.offline(error) }
        let (_, http) = try await send(r)
        guard let token = http.value(forHTTPHeaderField: "set-auth-token"), !token.isEmpty else {
            throw APIError(status: http.statusCode, code: "no_token", message: "This server did not return a session for the app. Update the server.", body: Data())
        }
        return token
    }

    public func signOut() async {
        guard let r = try? request("POST", "/api/auth/sign-out", json: [String: String]()) else { return }
        _ = try? await send(r)
    }

    // MARK: Endpoints

    public func me() async throws(APIError) -> Me { try await call("GET", "/me", as: Me.self) }

    /// GET /sync with the last ETag. Nil on 304: nothing this viewer can see changed.
    public func sync(workspace: String, etag: String?) async throws(APIError) -> (data: Data, etag: String)? {
        let r: URLRequest
        do { r = try request("GET", "/api/v1/workspaces/\(workspace)/sync", headers: etag.map { ["if-none-match": $0] } ?? [:]) } catch { throw APIError.offline(error) }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: r) } catch { throw APIError.offline(error) }
        guard let http = response as? HTTPURLResponse else { throw APIError(status: 0, code: "offline", message: "No response.", body: Data()) }
        if http.statusCode == 304 { return nil }
        if http.statusCode >= 400 { throw Self.failure(data, http) }
        return (data, http.value(forHTTPHeaderField: "etag") ?? "")
    }

    public func task(workspace: String, id: String) async throws(APIError) -> TaskDetail {
        struct W: Decodable, Sendable { var task: TaskDetail }
        return try await call("GET", "/workspaces/\(workspace)/tasks/\(id)", as: W.self).task
    }

    public struct TaskUpdate: Encodable, Sendable {
        public var title: String?
        public var body: String?
        public var state: String?
        public var stateReason: String??
        public var fields: [String: FieldInput?]?

        public init(title: String? = nil, body: String? = nil, state: String? = nil, stateReason: String?? = nil, fields: [String: FieldInput?]? = nil) {
            self.title = title
            self.body = body
            self.state = state
            self.stateReason = stateReason
            self.fields = fields
        }

        private enum Keys: String, CodingKey { case title, body, state, stateReason, fields }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encodeIfPresent(title, forKey: .title)
            try c.encodeIfPresent(body, forKey: .body)
            try c.encodeIfPresent(state, forKey: .state)
            if let stateReason { try c.encode(stateReason, forKey: .stateReason) }
            if let fields {
                var f = c.nestedContainer(keyedBy: AnyKey.self, forKey: .fields)
                for (k, v) in fields {
                    if let v { try f.encode(v, forKey: AnyKey(k)) } else { try f.encodeNil(forKey: AnyKey(k)) }
                }
            }
        }
    }

    public func updateTask(workspace: String, id: String, _ update: TaskUpdate) async throws(APIError) -> TaskView {
        struct W: Decodable, Sendable { var task: TaskView }
        return try await call("PATCH", "/workspaces/\(workspace)/tasks/\(id)", json: update, as: W.self).task
    }

    public func createTask(workspace: String, repo: String, title: String, body: String?, fields: [String: FieldInput?]?) async throws(APIError) -> TaskView {
        struct Body: Encodable { var repoNodeId: String; var title: String; var body: String?; var fields: [String: FieldInput?]? }
        struct W: Decodable, Sendable { var task: TaskView }
        return try await call("POST", "/workspaces/\(workspace)/tasks", json: Body(repoNodeId: repo, title: title, body: body, fields: fields), as: W.self).task
    }

    public func docs(workspace: String) async throws(APIError) -> DocsList {
        try await call("GET", "/workspaces/\(workspace)/docs", as: DocsList.self)
    }

    public func refreshDocs(workspace: String) async throws(APIError) {
        try await call("POST", "/workspaces/\(workspace)/docs/refresh")
    }

    public func doc(workspace: String, repo: String, path: String) async throws(APIError) -> Doc {
        struct W: Decodable, Sendable { var doc: Doc }
        return try await call("GET", "/workspaces/\(workspace)/docs/file", query: ["repo": repo, "path": path], as: W.self).doc
    }

    public func saveDoc(workspace: String, repo: String, path: String, baseSha: String, text: String) async throws(APIError) -> DocWriteResult {
        struct Body: Encodable { var repoNodeId: String; var path: String; var baseSha: String; var text: String }
        return try await call("PUT", "/workspaces/\(workspace)/docs/file", json: Body(repoNodeId: repo, path: path, baseSha: baseSha, text: text), as: DocWriteResult.self)
    }

    public func heartbeat(workspace: String, repo: String, path: String) async throws(APIError) -> [DocEditor] {
        struct Body: Encodable { var repoNodeId: String; var path: String }
        struct W: Decodable, Sendable { var editors: [DocEditor] }
        return try await call("POST", "/workspaces/\(workspace)/docs/presence", json: Body(repoNodeId: repo, path: path), as: W.self).editors
    }

    public func leave(workspace: String, repo: String, path: String) async {
        try? await call("DELETE", "/workspaces/\(workspace)/docs/presence", query: ["repo": repo, "path": path])
    }
}

/// A field write, `fieldInput` in routes.ts.
public enum FieldInput: Encodable, Sendable, Equatable {
    case singleSelect(String)
    case date(String)
    case text(String)
    case number(Double)
    case iteration(String)

    private enum Keys: String, CodingKey { case type, optionId, date, text, number, iterationId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .singleSelect(let id): try c.encode("single_select", forKey: .type); try c.encode(id, forKey: .optionId)
        case .date(let d): try c.encode("date", forKey: .type); try c.encode(d, forKey: .date)
        case .text(let t): try c.encode("text", forKey: .type); try c.encode(t, forKey: .text)
        case .number(let n): try c.encode("number", forKey: .type); try c.encode(n, forKey: .number)
        case .iteration(let id): try c.encode("iteration", forKey: .type); try c.encode(id, forKey: .iterationId)
        }
    }
}

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// `catch` inside a `Task {}` closure sees `any Error`, not the typed `APIError` the client
/// throws. These forward to the APIError, or describe any other error the same way.
extension Error {
    public var apiError: APIError {
        self as? APIError ?? APIError(status: 0, code: "unknown", message: localizedDescription, body: Data())
    }

    public var message: String { apiError.message }
    public var isOffline: Bool { apiError.isOffline }
    public var isUnauthenticated: Bool { apiError.isUnauthenticated }
}
