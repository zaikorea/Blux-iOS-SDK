import XCTest
@testable import BluxClient

/// signIn·signOut·유저 속성·푸시 토큰 요청이 큐에서 순서대로 나가고, bluxId를 보낼 때 읽는지 검증한다.
///
/// initialize 응답을 기다리는 상태는 큐 앞에 끝나지 않은 태스크를 두어 만든다. `EventQueue.shared`는
/// 한 번 initialize되면 되돌릴 수 없어서다. initialize 전 상태 자체는 `EventQueueTests`가 새 큐로 검증한다.
final class RequestOrderingTests: XCTestCase {
    private var guardian: SdkStateGuard!

    override func setUp() {
        super.setUp()
        guardian = SdkStateGuard()
        guardian.clear()
        EventQueue.shared.setInitialized()
        waitForEventQueueToDrain()

        SdkConfig.clientIdInUserDefaults = "app"
        SdkConfig.apiKeyInUserDefaults = "key"
        SdkConfig.bluxIdInUserDefaults = "stored"
        SdkConfig.deviceIdInUserDefaults = "device"
        StubURLProtocol.start()
    }

    override func tearDown() {
        waitForEventQueueToDrain()
        StubURLProtocol.stop()
        guardian.restore()
        guardian = nil
        super.tearDown()
    }

    // 앱을 7일 넘게 열지 않으면 저장된 익명 유저가 서버에서 지워진다. signIn이 initialize 응답을 기다리지
    // 않으면 그 지워진 ID로 나가 400으로 끝나고, 그 실행에서는 회원 식별이 되지 않는다.
    func testSignInWaitingInQueueUsesBluxIdStoredWhenItRuns() {
        let finishInitialize = holdQueue()
        let signedIn = expectation(description: "signIn completion")

        BluxClient.signIn(userId: "member") { error in
            XCTAssertNil(error)
            signedIn.fulfill()
        }
        // initialize 응답이 새 익명 유저의 ID를 저장한다.
        SdkConfig.bluxIdInUserDefaults = "fresh"
        StubURLProtocol.respond(toPathSuffix: "/sign-in", bluxId: "member-blux-id")
        finishInitialize()

        wait(for: [signedIn], timeout: 15.0)
        XCTAssertEqual(pathsAfterBluxUsers(), ["fresh/sign-in"])
        XCTAssertEqual(SdkConfig.bluxIdInUserDefaults, "member-blux-id")
        XCTAssertEqual(SdkConfig.userIdInUserDefaults, "member")
    }

    // signIn 응답이 오기 전에 부른 signOut이 머지로 지워진 익명 유저 ID로 나가면 로그아웃이 반영되지 않는다.
    func testSignOutCalledDuringSignInUsesBluxIdFromSignInResponse() {
        let signInRequested = expectation(description: "sign-in request")
        let signOutRequested = expectation(description: "sign-out request")
        StubURLProtocol.observeRequests { path in
            if path.hasSuffix("/sign-in") { signInRequested.fulfill() }
            if path.hasSuffix("/sign-out") { signOutRequested.fulfill() }
        }
        StubURLProtocol.respond(toPathSuffix: "/sign-in", bluxId: "member-blux-id")
        StubURLProtocol.respond(toPathSuffix: "/sign-out", bluxId: "anonymous-blux-id")
        StubURLProtocol.holdResponse(toPathSuffix: "/sign-in")

        BluxClient.signIn(userId: "member")
        wait(for: [signInRequested], timeout: 15.0)
        BluxClient.signOut()
        StubURLProtocol.releaseHeldResponse()

        wait(for: [signOutRequested], timeout: 15.0)
        waitForEventQueueToDrain()
        XCTAssertEqual(pathsAfterBluxUsers(), ["stored/sign-in", "member-blux-id/sign-out"])
        XCTAssertEqual(SdkConfig.bluxIdInUserDefaults, "anonymous-blux-id")
        XCTAssertNil(SdkConfig.userIdInUserDefaults)
    }

    // signOut은 대기 중인 요청을 버리지 않는다. sign-out도 큐로 나가므로 앞선 요청은 그보다 먼저,
    // 이전 유저의 bluxId로 나간다. 버리면 로그아웃 직전에 바꾼 수신 동의가 서버에 가지 않는다.
    func testUserPropertiesSetRightBeforeSignOutAreSentBeforeSignOut() {
        BluxClient.setUserPropertiesData(userProperties: ["marketing_notification_consent": false])
        BluxClient.signOut()

        waitForEventQueueToDrain()
        XCTAssertEqual(pathsAfterBluxUsers(), ["stored/update-properties", "stored/sign-out"])
    }

    func testRequestsWaitingBeforeSignOutAreSentBeforeSignOut() {
        let finishInitialize = holdQueue()

        DeviceService.updatePushToken("token")
        BluxClient.setUserPropertiesData(userProperties: ["age": 30])
        BluxClient.signOut()
        finishInitialize()

        waitForEventQueueToDrain()
        XCTAssertEqual(
            pathsAfterBluxUsers(),
            ["stored/devices/device", "stored/update-properties", "stored/sign-out"]
        )
    }

    func testSignInWaitingBeforeSignOutIsSentFirstAndSignOutUsesItsBluxId() {
        let finishInitialize = holdQueue()
        let signedIn = expectation(description: "signIn completion")
        StubURLProtocol.respond(toPathSuffix: "/sign-in", bluxId: "member-blux-id")
        StubURLProtocol.respond(toPathSuffix: "/sign-out", bluxId: "anonymous-blux-id")

        BluxClient.signIn(userId: "member") { error in
            XCTAssertNil(error)
            signedIn.fulfill()
        }
        BluxClient.signOut()
        finishInitialize()

        wait(for: [signedIn], timeout: 15.0)
        waitForEventQueueToDrain()
        XCTAssertEqual(pathsAfterBluxUsers(), ["stored/sign-in", "member-blux-id/sign-out"])
        XCTAssertEqual(SdkConfig.bluxIdInUserDefaults, "anonymous-blux-id")
        XCTAssertNil(SdkConfig.userIdInUserDefaults)
    }

    func testUserPropertiesWaitingInQueueUseBluxIdStoredWhenTheyRun() {
        let finishInitialize = holdQueue()

        BluxClient.setUserPropertiesData(userProperties: ["age": 30])
        BluxClient.setCustomUserProperties(customUserProperties: ["tier": "gold"])
        SdkConfig.bluxIdInUserDefaults = "fresh"
        finishInitialize()

        waitForEventQueueToDrain()
        XCTAssertEqual(pathsAfterBluxUsers(), ["fresh/update-properties", "fresh/update-properties"])
    }

    // MARK: - Helpers

    /// 큐 맨 앞에 끝나지 않은 태스크를 둔다. 돌려준 클로저를 부르면 끝난다.
    private func holdQueue() -> () -> Void {
        let started = expectation(description: "queue held")
        var finish: (() -> Void)?
        EventQueue.shared.addEvent { done in
            finish = done
            started.fulfill()
        }
        wait(for: [started], timeout: 15.0)
        return { finish?() }
    }

    /// 받은 요청 경로에서 `/blux-users/` 뒤만 남긴다. 앞부분은 stage에 따라 달라진다.
    private func pathsAfterBluxUsers() -> [String] {
        StubURLProtocol.paths.compactMap { $0.components(separatedBy: "/blux-users/").last }
    }
}
