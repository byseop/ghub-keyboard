// G Hub 에이전트와의 연결. G Hub 화면이 쓰는 것과 같은 로컬 웹소켓(ws://127.0.0.1:9010)이다.

import Foundation

final class GHubAgent: NSObject, URLSessionWebSocketDelegate {
    /// 연결 상태가 바뀔 때 (메인 스레드에서 호출)
    var onConnectionChange: ((Bool) -> Void)?
    /// G Hub가 매크로 실행 요청에 오류를 돌려줬을 때 (메인 스레드에서 호출)
    var onError: ((String) -> Void)?

    private let queue = DispatchQueue(label: "ghubkeyboard.agent")
    private lazy var session: URLSession = {
        let ops = OperationQueue()
        ops.underlyingQueue = queue
        ops.maxConcurrentOperationCount = 1
        return URLSession(configuration: .ephemeral, delegate: self, delegateQueue: ops)
    }()

    private let lock = NSLock()
    private var task: URLSessionWebSocketTask?   // lock으로 보호
    private var connected = false                // lock으로 보호
    private var messageId = 0                    // lock으로 보호
    private var stopping = false                 // queue에서만 사용

    var isConnected: Bool { lock.sync { connected } }

    func start() {
        queue.async { self.connect() }
    }

    func stop() {
        queue.async {
            self.stopping = true
            let t = self.lock.sync { self.task }
            t?.cancel(with: .goingAway, reason: nil)
        }
    }

    /// 매크로 시작/멈춤 요청. 연결되지 않았으면 보내지 않는다 (늦게 전송되면 엉뚱한 때 매크로가 실행되므로).
    /// triggerId는 G Hub가 "어느 버튼이 눌렸는지"를 구분하는 값이라, 키마다 다르게 주면 매크로를 동시에 따로 돌릴 수 있다.
    @discardableResult
    func play(macroId: String, triggerId: String, start: Bool) -> Bool {
        // 매크로 ID는 G Hub 설정에서 온 값이므로, JSON을 깨뜨릴 수 있는 형식이면 보내지 않는다
        guard Self.isSafe(macroId, extra: "-"), Self.isSafe(triggerId, extra: "_-") else { return false }
        lock.lock()
        guard connected, let t = task else { lock.unlock(); return false }
        messageId += 1
        let id = messageId
        lock.unlock()

        let json = "{\"msgId\":\"\(id)\",\"verb\":\"SET\",\"path\":\"/macro/playback\",\"payload\":{\"macroId\":\"\(macroId)\",\"operation\":\"\(start ? "START" : "STOP")\",\"triggerId\":\"\(triggerId)\"}}"
        t.send(.string(json)) { _ in }
        return true
    }

    private static func isSafe(_ s: String, extra: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { c in
            (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || (c >= "0" && c <= "9") || extra.unicodeScalars.contains(c)
        }
    }

    // MARK: - 연결 (queue에서 실행)

    private func connect() {
        guard !stopping else { return }
        var request = URLRequest(url: URL(string: "ws://127.0.0.1:9010")!)
        request.setValue("file://", forHTTPHeaderField: "Origin")
        request.setValue("json", forHTTPHeaderField: "Sec-WebSocket-Protocol")
        request.timeoutInterval = 3
        let t = session.webSocketTask(with: request)
        t.maximumMessageSize = 4 * 1024 * 1024   // 비정상적으로 큰 메시지는 연결을 끊는다 (메모리 고갈 방지)
        lock.sync { task = t }
        t.resume()

        // 3초 안에 연결되지 않으면 끊고 다시 시도한다
        queue.asyncAfter(deadline: .now() + 3) { [weak self, weak t] in
            guard let self = self, let t = t else { return }
            let stale = self.lock.sync { self.task === t && !self.connected }
            if stale { t.cancel() }
        }
    }

    private func receive(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message { self.handle(text) }
                self.receive(t)
            case .failure:
                t.cancel()
            }
        }
    }

    private func handle(_ text: String) {
        guard text.contains("/macro/playback"),
              let obj = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let result = obj["result"] as? [String: Any],
              let code = result["code"] as? String, code != "SUCCESS" else { return }
        let what = result["what"] as? String ?? ""
        let message = what.isEmpty ? code : "\(code) - \(what)"
        DispatchQueue.main.async { self.onError?(message) }
    }

    private func closed(_ t: URLSessionTask) {
        let wasCurrent: Bool = lock.sync {
            guard task === t else { return false }
            task = nil
            return true
        }
        guard wasCurrent else { return }
        setConnected(false)
        // G Hub가 꺼져 있으면 잠시 후 다시 연결
        if !stopping { queue.asyncAfter(deadline: .now() + 2) { self.connect() } }
    }

    private func setConnected(_ value: Bool) {
        let changed: Bool = lock.sync {
            guard connected != value else { return false }
            connected = value
            return true
        }
        if changed { DispatchQueue.main.async { self.onConnectionChange?(value) } }
    }

    // MARK: - URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        guard lock.sync({ task === webSocketTask }) else { return }
        setConnected(true)
        receive(webSocketTask)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        closed(webSocketTask)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        closed(task)
    }
}

extension NSLock {
    func sync<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
