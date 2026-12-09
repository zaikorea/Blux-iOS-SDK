//
//  EventQueue.swift
//  BluxClient
//
//  Created by jihoon on 11/12/24.
//
import Foundation

/// 저장된 bluxId·deviceId로 보내는 요청(이벤트, signIn, signOut, 유저 속성, 푸시 토큰)을 한 줄로 세운다.
///
/// initialize 응답 전에는 실행하지 않는다. 저장된 bluxId는 지난 실행의 값이라 서버에서 이미 지워졌을 수
/// 있고(7일 넘게 열지 않은 앱의 익명 유저), 그 ID로 보낸 요청은 400으로 끝난다. 한 번에 하나만 실행하므로
/// 앞선 signIn·signOut 응답이 bluxId를 바꾼 뒤에 다음 요청이 그 값을 읽는다.
class EventQueue {
    static let shared = EventQueue()

    private struct QueuedTask {
        /// 완료 시 done()을 호출해야 함
        let run: (@escaping () -> Void) -> Void
        let survivesSessionBoundary: Bool
        let onDropped: (() -> Void)?
    }

    private var eventsQueue: [QueuedTask] = []
    private var isProcessing = false
    private var isInitialized = false
    private let queue = DispatchQueue(label: "eventQueue")

    /// 앱 코드는 `shared`만 쓴다. 테스트가 initialize 전 상태의 큐를 만들 수 있게 열어 둔다.
    init() {}

    /// 대기 중인 태스크의 실행을 시작한다. initialize가 성공했거나, 실패했지만 지난 실행의 ID가 남아 있을 때 호출.
    func setInitialized() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.isInitialized = true
            self.processNext()
        }
    }

    /// 세션 경계(credential 변경, signOut)에서 대기 중인 태스크 제거.
    /// isInitialized는 건드리지 않아 이후 신규 addEvent는 정상 처리된다.
    func clearPending() {
        dropPending { !$0.survivesSessionBoundary }
    }

    /// initialize가 실패했고 보낼 ID도 없을 때 호출. 결과를 기다리는 호출자가 있는 태스크만 버려 실패를 알리고,
    /// 나머지는 다음 initialize 성공 때 보내도록 둔다.
    func notifyInitializeFailed() {
        dropPending { $0.onDropped != nil }
    }

    /// 동기 작업용 (기존 호환)
    func addEvent(_ eventTask: @escaping () -> Void) {
        addEvent { done in
            eventTask()
            done()
        }
    }

    /// 비동기 작업용 (완료 시 done 호출 필요)
    /// - Parameters:
    ///   - survivesSessionBoundary: 세션 경계에서도 버리지 않는다. 유저가 아니라 디바이스에 속한 요청(푸시 토큰)에 쓴다.
    ///   - onDropped: 실행되지 못하고 버려질 때 부른다. 결과를 기다리는 호출자(signIn의 completion)가 응답 없이 남지 않게 한다.
    func addEvent(
        survivesSessionBoundary: Bool = false,
        onDropped: (() -> Void)? = nil,
        _ eventTask: @escaping (@escaping () -> Void) -> Void
    ) {
        let task = QueuedTask(
            run: eventTask,
            survivesSessionBoundary: survivesSessionBoundary,
            onDropped: onDropped
        )
        queue.async { [weak self] in
            self?.eventsQueue.append(task)
            self?.processNext()
        }
    }

    private func dropPending(where shouldDrop: @escaping (QueuedTask) -> Bool) {
        queue.async { [weak self] in
            guard let self = self else { return }
            let dropped = self.eventsQueue.filter(shouldDrop)
            self.eventsQueue.removeAll(where: shouldDrop)
            dropped.forEach { $0.onDropped?() }
        }
    }

    private func processNext() {
        queue.async { [weak self] in
            guard let self = self,
                  self.isInitialized,
                  !self.isProcessing,
                  !self.eventsQueue.isEmpty
            else { return }

            self.isProcessing = true
            // 실행 시작 = 큐에서 이탈. 이후 clearPending이 와도 실행 중 태스크와 무관하고,
            // done 시점에 위치 기반 제거를 할 필요가 없다.
            let nextTask = self.eventsQueue.removeFirst()

            nextTask.run { [weak self] in
                guard let self = self else { return }
                self.queue.async {
                    self.isProcessing = false
                    self.processNext()
                }
            }
        }
    }
}
