import Foundation

enum APIError: Error, LocalizedError, Equatable {
    case unauthorized
    case server(Int, String)
    case invalidResponse
    case invalidConfiguration
    case sessionNotSaved
    case validation(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Your session has expired. Please sign in again."
        case .server(_, let message): return message
        case .invalidResponse: return "The server returned an unexpected response. Please try again."
        case .invalidConfiguration: return "The app's secure server address is not configured correctly."
        case .sessionNotSaved: return "Your sign-in could not be securely saved. Please try again."
        case .validation(let message): return message
        }
    }

    var isConflict: Bool {
        if case .server(409, _) = self { return true }
        return false
    }
}

@MainActor
protocol DealAPI {
    var hasStoredSession: Bool { get }
    func currentUser() async throws -> AppUser?
    func login(email: String, password: String) async throws -> AppUser
    func register(name: String, email: String, password: String) async throws -> AppUser
    func fetchDeals() async throws -> [Deal]
    func saveDeal(_ deal: Deal, isNew: Bool) async throws -> String?
    func deleteDeal(id: String) async throws
    func fetchTasks(date: String) async throws -> [DailyTask]
    func createTask(_ task: DailyTask) async throws -> DailyTask
    func updateTask(_ task: DailyTask) async throws
    func deleteTask(id: String) async throws
    func fetchGoal() async throws -> Int
    func saveGoal(_ goal: Int) async throws
    func deleteAccount(password: String) async throws
    func logout() async throws
    func clearSession()
}

/// An unexpected redirect must never carry the session to a different origin.
/// The API has stable HTTPS paths, so the native client rejects every redirect.
final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class APIClient: DealAPI {
    private let baseURL: URL
    private let session: URLSession
    private let storage: SessionStorage
    private var credential: SessionCredential?
    private var sessionGeneration: Int = 0
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init(baseURL: URL = URL(string: "https://ezdealtrack.com")!,
         storage: SessionStorage? = nil, session: URLSession? = nil) {
        self.baseURL = baseURL
        let storage = storage ?? SessionKeychain(service: "com.ezdealtrack.ios.session.\(baseURL.host ?? "invalid")")
        self.storage = storage
        self.credential = try? storage.read()
        if let credential, credential.expiresAt <= Date() {
            self.credential = nil
            try? storage.remove()
        }
        if let session { self.session = session }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.timeoutIntervalForRequest = 25
            configuration.timeoutIntervalForResource = 45
            self.session = URLSession(configuration: configuration, delegate: NoRedirectDelegate(), delegateQueue: nil)
        }
    }

    var hasStoredSession: Bool { credential != nil }

    func clearSession() {
        sessionGeneration += 1
        credential = nil
        try? storage.remove()
    }

    func currentUser() async throws -> AppUser? {
        let response: UserResponse = try await request("/api/auth/me", refreshSession: true)
        if response.user == nil { clearSession() }
        return response.user
    }

    func login(email: String, password: String) async throws -> AppUser {
        clearSession()
        let response: UserResponse = try await request("/api/auth/login", method: "POST",
            body: LoginBody(email: email, password: password), authenticated: false, refreshSession: true)
        guard let user = response.user, credential != nil else { throw APIError.sessionNotSaved }
        return user
    }

    func register(name: String, email: String, password: String) async throws -> AppUser {
        clearSession()
        let response: UserResponse = try await request("/api/auth/register", method: "POST",
            body: RegisterBody(name: name, email: email, password: password), authenticated: false, refreshSession: true)
        guard let user = response.user, credential != nil else { throw APIError.sessionNotSaved }
        return user
    }

    func fetchDeals() async throws -> [Deal] {
        let response: DealsResponse = try await request("/api/deals")
        return response.deals
    }

    func saveDeal(_ deal: Deal, isNew: Bool) async throws -> String? {
        let response: OperationResponse = try await request("/api/deals", method: isNew ? "POST" : "PUT",
            body: DealWriteBody(deal: deal, expectedUpdatedAt: isNew ? nil : deal.updatedAt))
        guard response.ok else { throw APIError.invalidResponse }
        return response.updatedAt
    }

    func deleteDeal(id: String) async throws {
        let _: OperationResponse = try await request("/api/deals", method: "DELETE", query: [URLQueryItem(name: "id", value: id)])
    }

    func fetchTasks(date: String) async throws -> [DailyTask] {
        let response: TasksResponse = try await request("/api/tasks", query: [URLQueryItem(name: "date", value: date)])
        return response.tasks
    }

    func createTask(_ task: DailyTask) async throws -> DailyTask {
        let response: TaskResponse = try await request("/api/tasks", method: "POST", body: task)
        return response.task
    }

    func updateTask(_ task: DailyTask) async throws {
        let _: OperationResponse = try await request("/api/tasks", method: "PUT", body: task)
    }

    func deleteTask(id: String) async throws {
        let _: OperationResponse = try await request("/api/tasks", method: "DELETE", query: [URLQueryItem(name: "id", value: id)])
    }

    func fetchGoal() async throws -> Int {
        let response: GoalResponse = try await request("/api/settings")
        return response.monthlyGoal
    }

    func saveGoal(_ goal: Int) async throws {
        let _: GoalResponse = try await request("/api/settings", method: "PUT", body: GoalResponse(monthlyGoal: goal))
    }

    func deleteAccount(password: String) async throws {
        let response: OperationResponse = try await request("/api/auth/account", method: "DELETE",
            body: DeleteAccountBody(password: password, confirmation: "DELETE"))
        guard response.ok else { throw APIError.invalidResponse }
        clearSession()
    }

    func logout() async throws {
        let previousCredential = credential
        // Local sign-out must survive termination while server revocation is pending.
        // A later login owns a different generation and must never be cleared here.
        clearSession()
        guard let previousCredential else { return }
        let _: OperationResponse = try await request("/api/auth/logout", method: "POST",
            authenticated: false, credentialOverride: previousCredential)
    }

    private func request<Response: Decodable>(_ path: String, method: String = "GET", body: Encodable? = nil,
                                             query: [URLQueryItem] = [], authenticated: Bool = true,
                                             refreshSession: Bool = false,
                                             credentialOverride: SessionCredential? = nil) async throws -> Response {
        guard baseURL.scheme?.lowercased() == "https", baseURL.host != nil,
              baseURL.user == nil, baseURL.password == nil, path.hasPrefix("/api/"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidConfiguration
        }
        components.path = path
        components.queryItems = query.isEmpty ? nil : query
        components.fragment = nil
        guard let url = components.url else { throw APIError.invalidConfiguration }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { request.httpBody = try encoder.encode(AnyEncodable(body)) }
        if authenticated || credentialOverride != nil {
            let requestCredential = credentialOverride ?? credential
            guard let requestCredential, requestCredential.expiresAt > Date(),
                  UUID(uuidString: requestCredential.token) != nil else {
                if credentialOverride == nil { clearSession() }
                throw APIError.unauthorized
            }
            request.setValue("mdt_session=\(requestCredential.token)", forHTTPHeaderField: "Cookie")
        }
        let generation = sessionGeneration
        let (data, response) = try await session.data(for: request)
        guard generation == sessionGeneration else { throw CancellationError() }
        guard let response = response as? HTTPURLResponse,
              response.url?.host?.lowercased() == baseURL.host?.lowercased(),
              response.url?.scheme?.lowercased() == "https",
              response.url?.port == baseURL.port else { throw APIError.invalidResponse }
        if response.statusCode == 401, authenticated {
            clearSession()
            throw APIError.unauthorized
        }
        guard (200...299).contains(response.statusCode) else {
            let message = (try? decoder.decode(ErrorResponse.self, from: data))?.error
                ?? "The server could not complete this request. Please try again."
            throw APIError.server(response.statusCode, message)
        }
        if refreshSession { try persistCookie(from: response) }
        do { return try decoder.decode(Response.self, from: data) }
        catch { throw APIError.invalidResponse }
    }

    private func persistCookie(from response: HTTPURLResponse) throws {
        guard let header = response.value(forHTTPHeaderField: "Set-Cookie") else { return }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: baseURL)
        guard let cookie = cookies.first(where: { $0.name == "mdt_session" }),
              cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() == baseURL.host?.lowercased(),
              cookie.isSecure, UUID(uuidString: cookie.value) != nil,
              let expiry = cookie.expiresDate, expiry > Date() else { throw APIError.invalidResponse }
        let updated = SessionCredential(token: cookie.value, expiresAt: expiry)
        do { try storage.write(updated); credential = updated }
        catch { throw APIError.sessionNotSaved }
    }
}

private struct AnyEncodable: Encodable {
    private let encodeValue: (Encoder) throws -> Void
    init(_ value: Encodable) { encodeValue = value.encode(to:) }
    func encode(to encoder: Encoder) throws { try encodeValue(encoder) }
}

struct UserResponse: Decodable { let user: AppUser? }
struct DealsResponse: Decodable { let deals: [Deal] }
struct TasksResponse: Decodable { let tasks: [DailyTask] }
private struct TaskResponse: Decodable { let task: DailyTask }
private struct ErrorResponse: Decodable { let error: String }
private struct OperationResponse: Decodable { let ok: Bool; let updatedAt: String? }
private struct LoginBody: Encodable { let email: String; let password: String }
private struct RegisterBody: Encodable { let name: String; let email: String; let password: String }
private struct DeleteAccountBody: Encodable { let password: String; let confirmation: String }
private struct GoalResponse: Codable { let monthlyGoal: Int }

private struct DealWriteBody: Encodable {
    let deal: Deal
    let expectedUpdatedAt: String?
    private enum CodingKeys: String, CodingKey { case expectedUpdatedAt }
    func encode(to encoder: Encoder) throws {
        try deal.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(expectedUpdatedAt, forKey: .expectedUpdatedAt)
    }
}
