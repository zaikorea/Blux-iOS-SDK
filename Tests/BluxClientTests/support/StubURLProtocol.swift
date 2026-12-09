import Foundation

/// `URLSession.shared`의 요청을 가로채 네트워크 없이 응답한다. `HTTPClient`가 `URLSession.shared`를 쓰므로
/// `URLProtocol.registerClass`로 등록하면 SDK의 모든 요청이 여기로 온다.
///
/// 사용:
///   override func setUp() { super.setUp(); StubURLProtocol.start() }
///   override func tearDown() { StubURLProtocol.stop(); super.tearDown() }
final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var recordedPaths: [String] = []
    private static var bluxIdByPathSuffix: [String: String] = [:]
    private static var heldPathSuffix: String?
    private static var heldResponse = DispatchSemaphore(value: 0)
    private static var onRequest: ((String) -> Void)?

    /// 받은 요청의 경로. 받은 순서대로.
    static var paths: [String] {
        lock.lock(); defer { lock.unlock() }
        return recordedPaths
    }

    static func start() {
        reset()
        URLProtocol.registerClass(StubURLProtocol.self)
    }

    static func stop() {
        URLProtocol.unregisterClass(StubURLProtocol.self)
        reset()
    }

    /// 받은 요청 기록과 응답 설정을 지운다.
    static func reset() {
        lock.lock(); defer { lock.unlock() }
        recordedPaths = []
        bluxIdByPathSuffix = [:]
        heldPathSuffix = nil
        heldResponse = DispatchSemaphore(value: 0)
        onRequest = nil
    }

    /// 경로가 `suffix`로 끝나는 요청에 돌려줄 `blux_user_id`. 정하지 않은 경로는 "stub-blux-id"를 받는다.
    static func respond(toPathSuffix suffix: String, bluxId: String) {
        lock.lock(); defer { lock.unlock() }
        bluxIdByPathSuffix[suffix] = bluxId
    }

    /// 경로가 `suffix`로 끝나는 요청의 응답을 `releaseHeldResponse()`까지 미룬다.
    static func holdResponse(toPathSuffix suffix: String) {
        lock.lock(); defer { lock.unlock() }
        heldPathSuffix = suffix
    }

    static func releaseHeldResponse() {
        heldResponse.signal()
    }

    /// 요청을 받을 때마다 경로를 넘긴다.
    static func observeRequests(_ observer: @escaping (String) -> Void) {
        lock.lock(); defer { lock.unlock() }
        onRequest = observer
    }

    override class func canInit(with _: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? ""

        Self.lock.lock()
        Self.recordedPaths.append(path)
        let bluxId = Self.bluxIdByPathSuffix.first { path.hasSuffix($0.key) }?.value ?? "stub-blux-id"
        let isHeld = Self.heldPathSuffix.map { path.hasSuffix($0) } ?? false
        let heldResponse = Self.heldResponse
        let observer = Self.onRequest
        Self.lock.unlock()

        observer?(path)

        DispatchQueue.global().async { [self] in
            if isHeld { heldResponse.wait() }

            guard let url = request.url,
                  let response = HTTPURLResponse(
                      url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                      headerFields: ["Content-Type": "application/json"]
                  )
            else { return }
            let body = #"{"blux_user_id":"\#(bluxId)","device_id":"device"}"#
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
