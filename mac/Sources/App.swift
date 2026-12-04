// G Hub Keyboard (macOS)
// 키보드의 지정한 키로 G Hub 매크로를 실행한다.
//
// 동작 방식은 Windows 판과 같다.
//  1. G Hub 설정(settings.db)에서 게임 프로필별 매크로 목록을 읽어 온다.
//  2. 트리거 키를 누르면 G Hub 에이전트(ws://127.0.0.1:9010)에 매크로 START를, 떼면 STOP을 보낸다.
//  3. 시작할 때 GitHub에서 최신 릴리스 버전 번호를 확인해서, 새 버전이 있으면 하단에 알려 준다.
// 메뉴 막대에 상주하며, 창을 닫아도 계속 동작한다.

import AppKit
import SwiftUI

@main
enum GHubKeyboardMain {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let engine = Engine()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private let connectionItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 이미 실행 중이면 그쪽을 앞으로 가져오고 끝낸다
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }

        setUpMainMenu()
        setUpStatusItem()
        engine.start()
        showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        engine.shutdown { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    @objc func showWindow() {
        if window == nil {
            let host = NSHostingController(rootView: MainView().environmentObject(engine))
            let w = NSWindow(contentViewController: host)
            w.title = "G Hub Keyboard v\(Engine.version)"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setContentSize(NSSize(width: 680, height: 580))
            w.center()
            window = w
        }
        // 창이 열려 있는 동안에는 Dock과 ⌘Tab에도 보이게 한다
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // 창을 닫으면 메뉴 막대에만 남는다 (매크로 실행은 계속된다)
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "G Hub Keyboard")
        let menu = NSMenu()
        menu.delegate = self
        connectionItem.isEnabled = false
        menu.addItem(connectionItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "창 열기", action: #selector(showWindow), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "G Hub Keyboard 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        connectionItem.title = engine.connected ? "● G Hub 연결됨" : "● G Hub에 연결하는 중..."
    }

    // 메뉴 막대 앱이라 기본 메뉴가 없으므로, 창에서 ⌘W / ⌘Q가 동작하도록 최소한의 메뉴를 둔다
    private func setUpMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "G Hub Keyboard 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "윈도우")
        windowMenu.addItem(withTitle: "닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.mainMenu = main
    }
}
