import XCTest
@testable import ezDealTrack

@MainActor
final class APIClientTests: XCTestCase {
    private let token = "11111111-2222-4333-8444-555555555555"

    func testLoginStoresOpaqueSessionAndDoesNotStorePassword() async throws {
        let (api, storage) = makeClient(signedIn: false)
        HTTPStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/auth/login")
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            return HTTPStub.Response(status: 200,
                headers: ["Set-Cookie": "mdt_session=11111111-2222-4333-8444-555555555555; Path=/; Expires=Thu, 01 Jan 2037 00:00:00 GMT; HttpOnly; Secure; SameSite=Lax"],
                body: #"{"user":{"id":"user-1","email":"sample@example.com","name":"Sample","isAdmin":false}}"#)
        }
        let user = try await api.login(email: "sample@example.com", password: "do-not-persist-this")
        XCTAssertEqual(user.id, "user-1")
        XCTAssertEqual(storage.value?.token, token)
        let persisted = try JSONEncoder().encode(XCTUnwrap(storage.value))
        XCTAssertFalse(String(decoding: persisted, as: UTF8.self).contains("do-not-persist-this"))
    }

    func testAuthenticatedRequestUsesSameWebsiteSessionCookie() async throws {
        let (api, _) = makeClient()
        HTTPStub.handler = { request in
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertEqual(request.url?.host, "ezdealtrack.com")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "mdt_session=11111111-2222-4333-8444-555555555555")
            XCTAssertFalse(request.httpShouldHandleCookies)
            return HTTPStub.Response(status: 200, body: #"{"deals":[]}"#)
        }
        let deals = try await api.fetchDeals()
        XCTAssertTrue(deals.isEmpty)
    }

    func testUnauthorizedResponseRevokesLocalSession() async throws {
        let (api, storage) = makeClient()
        HTTPStub.handler = { _ in HTTPStub.Response(status: 401, body: #"{"error":"Not logged in"}"#) }
        do {
            _ = try await api.fetchDeals()
            XCTFail("An expired session must fail.")
        } catch { XCTAssertEqual(error as? APIError, .unauthorized) }
        XCTAssertFalse(api.hasStoredSession)
        XCTAssertNil(storage.value)
    }

    func testNetworkFailureDoesNotDestroyValidSession() async {
        let (api, storage) = makeClient()
        HTTPStub.handler = { _ in throw URLError(.notConnectedToInternet) }
        do { _ = try await api.fetchDeals(); XCTFail("Expected an offline error") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        XCTAssertTrue(api.hasStoredSession)
        XCTAssertNotNil(storage.value)
    }

    func testHTTPConfigurationIsRejectedBeforeNetwork() async {
        let storage = MemorySessionStorage(value: SessionCredential(token: token, expiresAt: .distantFuture))
        let api = APIClient(baseURL: URL(string: "http://ezdealtrack.com")!, storage: storage)
        do { _ = try await api.fetchDeals(); XCTFail("Plain HTTP must not carry a session") }
        catch { XCTAssertEqual(error as? APIError, .invalidConfiguration) }
    }

    func testForeignOriginResponseCannotBecomeAuthenticated() async {
        let (api, storage) = makeClient(signedIn: false)
        HTTPStub.handler = { _ in
            HTTPStub.Response(status: 200, url: URL(string: "https://other.example.com/api/auth/login"),
                              body: #"{"user":{"id":"user-1","email":"sample@example.com","name":"Sample","isAdmin":false}}"#)
        }
        do { _ = try await api.login(email: "sample@example.com", password: "sample-pass"); XCTFail("Foreign origin must fail") }
        catch { XCTAssertEqual(error as? APIError, .invalidResponse) }
        XCTAssertNil(storage.value)
    }

    func testWriteIncludesExpectedVersionAndReturnsServerVersion() async throws {
        let (api, _) = makeClient()
        HTTPStub.handler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            let body = try JSONSerialization.jsonObject(with: HTTPStub.body(of: request)) as? [String: Any]
            XCTAssertEqual(body?["customerName"] as? String, "Sample Customer")
            XCTAssertEqual(body?["expectedUpdatedAt"] as? String, "2026-11-30T11:00:00.000Z")
            return HTTPStub.Response(status: 200, body: #"{"ok":true,"updatedAt":"2026-11-30T11:00:00.001Z"}"#)
        }
        let deal = Deal(customerName: "Sample Customer", updatedAt: "2026-11-30T11:00:00.000Z")
        let version = try await api.saveDeal(deal, isNew: false)
        XCTAssertEqual(version, "2026-11-30T11:00:00.001Z")
    }

    func testWrongDeletionPasswordDoesNotEraseSession() async {
        let (api, storage) = makeClient()
        HTTPStub.handler = { request in
            XCTAssertEqual(request.httpMethod, "DELETE")
            let body = try JSONSerialization.jsonObject(with: HTTPStub.body(of: request)) as? [String: Any]
            XCTAssertEqual(body?["confirmation"] as? String, "DELETE")
            return HTTPStub.Response(status: 403, body: #"{"error":"Password is incorrect."}"#)
        }
        do { try await api.deleteAccount(password: "incorrect"); XCTFail("Invalid password must fail") }
        catch { XCTAssertEqual(error as? APIError, .server(403, "Password is incorrect.")) }
        XCTAssertNotNil(storage.value)
    }

    func testExpiredStoredCookieIsDiscardedAtInitialization() {
        let storage = MemorySessionStorage(value: SessionCredential(token: token, expiresAt: .distantPast))
        let api = APIClient(storage: storage)
        XCTAssertFalse(api.hasStoredSession)
        XCTAssertNil(storage.value)
    }

    func testLogoutClearsKeychainAfterOfflineFailure() async {
        let (api, storage) = makeClient()
        HTTPStub.handler = { _ in throw URLError(.notConnectedToInternet) }
        do { try await api.logout(); XCTFail("Expected offline revocation failure") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
        XCTAssertNil(storage.value)
        XCTAssertFalse(api.hasStoredSession)
    }

    func testLogoutErasesKeychainBeforeNetworkAndDoesNotClearANewerLogin() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DelayedLogoutStub.self]
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: NoRedirectDelegate(), delegateQueue: nil)
        let storage = MemorySessionStorage(value: SessionCredential(token: token, expiresAt: .distantFuture))
        let api = APIClient(storage: storage, session: session)
        let received = expectation(description: "Old session revocation began")
        DelayedLogoutStub.logoutStarted = received
        defer {
            DelayedLogoutStub.pending?.finishLogout()
            DelayedLogoutStub.pending = nil
            DelayedLogoutStub.logoutStarted = nil
            session.invalidateAndCancel()
        }

        let oldLogout = Task { try await api.logout() }
        await fulfillment(of: [received], timeout: 5)
        XCTAssertNil(storage.value, "Local sign-out must persist before the server responds.")
        XCTAssertFalse(api.hasStoredSession)
        XCTAssertEqual(DelayedLogoutStub.pending?.request.value(forHTTPHeaderField: "Cookie"), "mdt_session=\(token)")

        _ = try await api.login(email: "new@example.com", password: "sample-password")
        XCTAssertEqual(storage.value?.token, DelayedLogoutStub.newToken)
        DelayedLogoutStub.pending?.finishLogout()
        DelayedLogoutStub.pending = nil
        do { try await oldLogout.value }
        catch { XCTAssertTrue(error is CancellationError, "A superseded response should be cancelled.") }
        XCTAssertTrue(api.hasStoredSession)
        XCTAssertEqual(storage.value?.token, DelayedLogoutStub.newToken,
                       "Completing an old logout must not erase the new session.")
    }

    private func makeClient(signedIn: Bool = true) -> (APIClient, MemorySessionStorage) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HTTPStub.self]
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: NoRedirectDelegate(), delegateQueue: nil)
        let storage = MemorySessionStorage(value: signedIn ? SessionCredential(token: token, expiresAt: .distantFuture) : nil)
        return (APIClient(storage: storage, session: session), storage)
    }
}

private final class DelayedLogoutStub: URLProtocol {
    static let newToken = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
    static var logoutStarted: XCTestExpectation?
    static var pending: DelayedLogoutStub?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if request.url?.path == "/api/auth/logout" {
            Self.pending = self
            Self.logoutStarted?.fulfill()
        } else {
            finish(headers: ["Set-Cookie": "mdt_session=\(Self.newToken); Path=/; Expires=Thu, 01 Jan 2037 00:00:00 GMT; HttpOnly; Secure; SameSite=Lax"],
                   body: #"{"user":{"id":"new-user","email":"new@example.com","name":"New","isAdmin":false}}"#)
        }
    }

    override func stopLoading() {}
    func finishLogout() { finish(headers: [:], body: #"{"ok":true}"#) }

    private func finish(headers: [String: String], body: String) {
        guard let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                            httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class MemorySessionStorage: SessionStorage {
    var value: SessionCredential?
    init(value: SessionCredential? = nil) { self.value = value }
    func read() throws -> SessionCredential? { value }
    func write(_ credential: SessionCredential) throws { value = credential }
    func remove() throws { value = nil }
}

private final class HTTPStub: URLProtocol {
    struct Response {
        let status: Int
        var headers: [String: String] = [:]
        var url: URL? = nil
        let body: String
    }
    static var handler: ((URLRequest) throws -> Response)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw URLError(.badServerResponse) }
            let result = try handler(request)
            guard let response = HTTPURLResponse(url: result.url ?? request.url!, statusCode: result.status,
                                                 httpVersion: "HTTP/1.1", headerFields: result.headers) else {
                throw URLError(.badServerResponse)
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(result.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}

    static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            result.append(contentsOf: buffer.prefix(count))
        }
        return result
    }
}
