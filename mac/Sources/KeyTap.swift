// 전체 키보드 입력 감지 (CGEventTap). '손쉬운 사용' 권한이 필요하다.
// 처리가 늦으면 macOS가 탭을 끄므로, 화면 스레드와 분리된 전용 스레드에서 돌린다.

import CoreGraphics
import Darwin
import Foundation

final class KeyTap {
    struct Event {
        let keyCode: UInt16
        let down: Bool
        let isModifier: Bool
        /// 다른 프로그램이 보낸 가상 입력 (G Hub 매크로와 이 앱의 내 매크로 입력 포함)
        let injected: Bool
        /// 키를 누르고 있어서 들어오는 반복 입력
        let isRepeat: Bool
        /// 입력 시각 (부팅 후 나노초)
        let timestamp: UInt64
    }

    /// 키 입력마다 탭 스레드에서 호출된다. true를 돌려주면 그 입력을 다른 프로그램에 전달하지 않는다.
    var handler: ((Event) -> Bool)?

    private var tap: CFMachPort?
    private var injectedByPid: [Int64: Bool] = [:]   // 탭 스레드에서만 사용
    private let debug = ProcessInfo.processInfo.environment["GHUBKB_DEBUG"] == "1"

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        if tap != nil { return true }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<KeyTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        self.tap = tap
        let thread = Thread {
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "KeyTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }

        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let down: Bool
        var isModifier = false
        switch type {
        case .keyDown:
            down = true
        case .keyUp:
            down = false
        case .flagsChanged:
            // 보조키는 눌림/뗌 대신 플래그 변화로 온다. 좌우를 구분하는 장치별 플래그로 판단한다.
            guard let bit = KeyNames.modifierBits[code] else { return pass }
            isModifier = true
            down = event.flags.rawValue & bit != 0
        default:
            return pass
        }

        let pid = event.getIntegerValueField(.eventSourceUnixProcessID)
        let injected = isInjected(pid)
        if debug {
            let state = event.getIntegerValueField(.eventSourceStateID)
            FileHandle.standardError.write(Data("[tap] type=\(type.rawValue) key=\(code) down=\(down) pid=\(pid) \(processPath(pid) ?? "-") state=\(state) injected=\(injected)\n".utf8))
        }

        let keyEvent = Event(keyCode: code, down: down, isModifier: isModifier, injected: injected,
                             isRepeat: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                             timestamp: event.timestamp)
        if let handler = handler, handler(keyEvent) {
            return nil
        }
        return pass
    }

    /// 실제 키보드 입력은 보낸 프로세스가 없거나(0) WindowServer다. 그 밖의 프로세스가 보낸 입력은 가상 입력으로 본다.
    private func isInjected(_ pid: Int64) -> Bool {
        if pid == 0 { return false }
        if let cached = injectedByPid[pid] { return cached }
        let path = processPath(pid) ?? ""
        let result = !path.hasSuffix("/WindowServer")
        if injectedByPid.count > 256 { injectedByPid.removeAll() }   // PID는 재사용되므로 오래 쌓아 두지 않는다
        injectedByPid[pid] = result
        return result
    }

    private func processPath(_ pid: Int64) -> String? {
        guard pid > 0, pid <= Int64(Int32.max) else { return nil }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(Int32(pid), &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}

enum KeyNames {
    /// 보조키 키 코드 → 그 키가 눌려 있을 때 켜지는 장치별 플래그
    static let modifierBits: [UInt16: UInt64] = [
        59: 0x0000_0001,   // 왼쪽 Control
        56: 0x0000_0002,   // 왼쪽 Shift
        60: 0x0000_0004,   // 오른쪽 Shift
        55: 0x0000_0008,   // 왼쪽 Command
        54: 0x0000_0010,   // 오른쪽 Command
        58: 0x0000_0020,   // 왼쪽 Option
        61: 0x0000_0040,   // 오른쪽 Option
        62: 0x0000_2000,   // 오른쪽 Control
        63: 0x0080_0000,   // fn
    ]

    static func isModifier(_ code: UInt16) -> Bool { modifierBits[code] != nil }

    static let escape: UInt16 = 53

    static func name(_ code: UInt16) -> String { names[code] ?? "키 \(code)" }

    private static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 10: "§",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "Return", 37: "L", 38: "J", 39: "'",
        40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`",
        51: "Delete", 53: "Esc",
        54: "오른쪽 ⌘", 55: "왼쪽 ⌘", 56: "왼쪽 ⇧", 57: "Caps Lock", 58: "왼쪽 ⌥", 59: "왼쪽 ⌃",
        60: "오른쪽 ⇧", 61: "오른쪽 ⌥", 62: "오른쪽 ⌃", 63: "fn",
        64: "F17", 65: "Num .", 67: "Num *", 69: "Num +", 71: "Num Clear", 75: "Num /", 76: "Num Enter", 78: "Num -",
        79: "F18", 80: "F19", 81: "Num =",
        82: "Num 0", 83: "Num 1", 84: "Num 2", 85: "Num 3", 86: "Num 4", 87: "Num 5", 88: "Num 6", 89: "Num 7",
        90: "F20", 91: "Num 8", 92: "Num 9", 93: "¥", 94: "_", 95: "Num ,",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 102: "영숫자", 103: "F11", 104: "한/영",
        105: "F13", 106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15", 114: "Help", 115: "Home",
        116: "Page Up", 117: "Forward Delete", 118: "F4", 119: "End", 120: "F2", 121: "Page Down", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
}
