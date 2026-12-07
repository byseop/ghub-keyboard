// 내 매크로: G Hub 없이 이 앱이 직접 키 입력을 만들어 보내는 매크로.
// 로지텍 기기가 없어서 G Hub에서 매크로를 만들 수 없을 때 쓴다.
// G Hub 매크로처럼 "키 누름 / 키 뗌 / 딜레이"를 순서대로 실행한다.

import CoreGraphics
import Foundation

enum LocalMode: String, Codable, CaseIterable, Identifiable {
    case once, held, toggle
    var id: String { rawValue }

    var macroMode: MacroMode {
        switch self {
        case .once: return .once
        case .held: return .held
        case .toggle: return .toggle
        }
    }

    var label: String {
        switch self {
        case .once: return "한 번 실행"
        case .held: return "누르고 있는 동안 반복"
        case .toggle: return "토글 (누르면 반복 시작, 다시 누르면 멈춤)"
        }
    }
}

enum MacroStep: Codable, Hashable {
    case down(UInt16)   // 키 누름
    case up(UInt16)     // 키 뗌
    case wait(Int)      // 딜레이 (밀리초)

    var description: String {
        switch self {
        case .down(let code): return "↓ \(KeyNames.name(code)) 누름"
        case .up(let code): return "↑ \(KeyNames.name(code)) 뗌"
        case .wait(let ms): return "⏱ \(ms)ms"
        }
    }

    var isWait: Bool { if case .wait = self { return true } else { return false } }
}

struct LocalMacro: Codable, Identifiable, Hashable {
    var id = "local-" + UUID().uuidString
    var name: String
    var mode: LocalMode
    var steps: [MacroStep]
    // 이 앱이 맨 앞에 있을 때만 실행한다. nil이면 어느 앱에서나 실행한다.
    var appBundleId: String? = nil
    var appName: String? = nil

    /// 맨 앞 앱에서 실행해도 되는지. 번들 ID나 앱 이름이 같으면 같은 앱으로 본다
    /// (런처와 실제 게임의 번들 ID가 다른 경우가 있어서 이름도 본다. 예: MapleStory Worlds).
    func allows(_ front: FrontApp?) -> Bool {
        guard appBundleId != nil || appName != nil else { return true }
        guard let front = front else { return false }
        if let id = appBundleId, let frontId = front.bundleId, id.caseInsensitiveCompare(frontId) == .orderedSame { return true }
        if let name = appName, let frontName = front.name, name.caseInsensitiveCompare(frontName) == .orderedSame { return true }
        return false
    }
}

enum LocalKeys {
    static let appId = "local"
    static let appName = "내 매크로"

    /// 목록에서 내 매크로를 적용 앱별로 묶어 보여 줄 때 쓰는 프로필 ID와 이름
    static func profileId(for macro: LocalMacro) -> String {
        guard let id = macro.appBundleId ?? macro.appName else { return appId }
        return appId + ":" + id
    }

    static func profileName(for macro: LocalMacro) -> String {
        guard let name = macro.appName ?? macro.appBundleId else { return appName }
        return appName + " · " + name
    }

    /// 보조키 키 코드 → 눌려 있을 때 켜지는 플래그
    static let modifierFlags: [UInt16: CGEventFlags] = [
        55: .maskCommand, 54: .maskCommand,
        56: .maskShift, 60: .maskShift,
        58: .maskAlternate, 61: .maskAlternate,
        59: .maskControl, 62: .maskControl,
        63: .maskSecondaryFn,
    ]

    static func load() -> [LocalMacro] {
        guard let data = UserDefaults.standard.data(forKey: "localMacros"),
              let macros = try? JSONDecoder().decode([LocalMacro].self, from: data) else { return [] }
        return macros
    }

    static func save(_ macros: [LocalMacro]) {
        if let data = try? JSONEncoder().encode(macros) {
            UserDefaults.standard.set(data, forKey: "localMacros")
        }
    }
}

/// 내 매크로를 실행한다. 트리거마다 전용 스레드에서 돌고, 멈춤 요청은 바로 반영된다.
/// 시작/멈춤의 의미는 G Hub와 같다: 누를 때 start, 뗄 때 stop.
///  - 한 번 실행: start에 한 번 끝까지 실행 (stop은 무시)
///  - 누르는 동안 반복: start부터 반복하고, stop이 오면 지금 돌고 있는 한 바퀴는 끝까지 실행한 뒤 멈춘다
///  - 토글: start마다 반복 시작/멈춤을 번갈아 함 (멈출 때도 한 바퀴는 끝까지 실행, stop은 무시)
/// 그래서 트리거 키를 살짝 눌렀다 떼도 매크로가 한 바퀴는 끝까지 실행된다 (G Hub와 같음).
/// 멈추거나 끝났을 때 매크로가 누른 채로 둔 키는 모두 뗀다.
final class LocalPlayer {
    private final class Run {
        // LocalPlayer.lock으로 보호
        var cancelled = false        // 즉시 멈춤 (설정 변경, 종료 등)
        var stopAfterPass = false    // 지금 바퀴를 마치고 멈춤
    }

    private let lock = NSLock()
    private var running: [String: Run] = [:]   // triggerId → 실행 중인 매크로
    private let source = CGEventSource(stateID: .hidSystemState)

    func start(_ macro: LocalMacro, triggerId: String) {
        lock.lock()
        if let run = running[triggerId] {
            switch macro.mode {
            case .once: break
            // 마지막 바퀴를 도는 중에 다시 누르면 멈추지 않고 계속 반복한다
            case .held: run.stopAfterPass = false
            case .toggle: run.stopAfterPass.toggle()
            }
            lock.unlock()
            return
        }
        let run = Run()
        running[triggerId] = run
        lock.unlock()

        let thread = Thread { [weak self] in
            self?.play(macro, run: run)
            self?.finish(triggerId, run)
        }
        thread.name = "LocalMacro"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop(triggerId: String, mode: LocalMode) {
        guard mode == .held else { return }
        lock.sync { running[triggerId]?.stopAfterPass = true }
    }

    func stopAll() {
        lock.sync {
            running.values.forEach { $0.cancelled = true }
            running.removeAll()
        }
    }

    private func finish(_ triggerId: String, _ run: Run) {
        lock.sync { if running[triggerId] === run { running[triggerId] = nil } }
    }

    private func isCancelled(_ run: Run) -> Bool { lock.sync { run.cancelled } }
    private func shouldStop(_ run: Run) -> Bool { lock.sync { run.cancelled || run.stopAfterPass } }

    private func play(_ macro: LocalMacro, run: Run) {
        var pressed: [UInt16] = []   // 누른 순서대로
        defer {
            // 누른 채로 남은 키를 나중에 누른 것부터 뗀다
            for code in pressed.reversed() { post(code, down: false, pressed: &pressed) }
        }
        repeat {
            let started = Date()
            for step in macro.steps {
                if isCancelled(run) { return }
                switch step {
                case .down(let code): post(code, down: true, pressed: &pressed)
                case .up(let code): post(code, down: false, pressed: &pressed)
                case .wait(let ms): sleep(Double(max(0, ms)) / 1000, run: run)
                }
            }
            if macro.mode == .once { return }
            // 딜레이 없이 반복하면 입력이 폭주하므로, 한 바퀴는 최소 15ms로 한다
            let elapsed = Date().timeIntervalSince(started)
            if elapsed < 0.015 { sleep(0.015 - elapsed, run: run) }
        } while !shouldStop(run)
    }

    /// 멈춤 요청을 10ms마다 확인하며 기다린다
    private func sleep(_ seconds: Double, run: Run) {
        let end = Date().addingTimeInterval(seconds)
        while !isCancelled(run) {
            let left = end.timeIntervalSinceNow
            if left <= 0 { return }
            Thread.sleep(forTimeInterval: min(left, 0.01))
        }
    }

    /// 키 하나를 누르거나 뗀다. 눌려 있는 보조키에 맞춰 플래그를 붙인다.
    private func post(_ code: UInt16, down: Bool, pressed: inout [UInt16]) {
        if down {
            if !pressed.contains(code) { pressed.append(code) }
        } else {
            pressed.removeAll { $0 == code }
        }
        // 실제 키보드처럼 보조키 플래그와 좌우를 구분하는 장치별 플래그를 함께 붙인다
        var flags: CGEventFlags = []
        for key in pressed {
            if let flag = LocalKeys.modifierFlags[key] { flags.insert(flag) }
            if let bit = KeyNames.modifierBits[key] { flags.insert(CGEventFlags(rawValue: bit)) }
        }

        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        if LocalKeys.modifierFlags[code] != nil { event.type = .flagsChanged }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }
}
