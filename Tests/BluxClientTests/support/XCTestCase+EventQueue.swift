import XCTest
@testable import BluxClient

extension XCTestCase {
    /// `EventQueue.shared`에 지금까지 들어간 태스크가 모두 끝날 때까지 기다린다. 큐가 initialize된 상태여야 한다.
    ///
    /// 큐는 싱글톤이라 앞선 테스트가 넣은 요청이 다음 테스트가 저장한 ID로 나갈 수 있다. ID를 저장하기 전에 부른다.
    func waitForEventQueueToDrain() {
        let drained = expectation(description: "event queue drained")
        EventQueue.shared.addEvent(survivesCredentialChange: true) { done in
            drained.fulfill()
            done()
        }
        wait(for: [drained], timeout: 15.0)
    }
}
