// 트리거 키와 매크로의 짝을 관리하고, 키 입력에 맞춰 매크로를 시작/멈춘다.
// 키 감지 스레드와 화면(메인) 스레드가 함께 쓰는 상태는 lock으로 보호한다.
// @Published 값은 메인 스레드에서만 바꾼다.

import AppKit
import ApplicationServices
import Foundation

/// 트리거 키 하나와 G Hub 매크로 하나의 짝. 바뀌는 값은 Engine.lock으로 보호한다.
final class Mapping {
    let id = UUID()
    let keyCode: UInt16
    let appId: String
    let macroId: String
    var enabled: Bool   // 끄면 키를 눌러도 실행하지 않고, 키 입력도 막지 않는다

    // 실행 상태
    var held = false, playing = false, toggledOn = false

    init(keyCode: UInt16, appId: String, macroId: String, enabled: Bool = true) {
        self.keyCode = keyCode
        self.appId = appId
        self.macroId = macroId
        self.enabled = enabled
    }

    // 키마다 다른 트리거 ID를 써서 G Hub가 각 키를 별개의 버튼처럼 다루게 한다
    var triggerId: String { "ghubkeyboard-mac-\(keyCode)" }
}

/// 목록에 보여 줄 한 줄
struct Row: Identifiable, Equatable {
    let id: UUID
    let keyName: String
    let appName: String
    let macroName: String
    let modeText: String
    let enabled: Bool
    let usable: Bool
    let running: Bool

    var stateText: String { running ? "● 실행" : enabled ? "대기" : "꺼짐" }
}

final class Engine: ObservableObject {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    static let repo = "byseop/ghub-keyboard"
    static let repoURL = URL(string: "https://github.com/\(repo)")!
    static let siteURL = URL(string: "https://gamer4.info")!

    @Published private(set) var rows: [Row] = []
    @Published private(set) var apps: [GApp] = []          // 내 매크로 + G Hub 프로필
    @Published private(set) var localMacros: [LocalMacro] = []
    @Published private(set) var connected = false
    @Published private(set) var statusText = ""
    @Published private(set) var statusIsError = false
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var update: (version: String, url: URL)?

    @Published var suppress = true {
        didSet { if !loading && oldValue != suppress { stopAll(); lock.sync { suppressFlag = suppress }; save() } }
    }
    @Published var gameOnly = true {
        didSet { if !loading { lock.sync { gameOnlyFlag = gameOnly }; save() } }
    }
    @Published var checkUpdates = true {
        didSet { if !loading { save() } }
    }
    @Published var showBuiltIn = false {
        didSet { if !loading && oldValue != showBuiltIn { save(); reloadMacros(showError: false) } }
    }

    private let agent = GHubAgent()
    private let player = LocalPlayer()
    private let tap = KeyTap()
    private var ghubApps: [GApp] = []
    private var loading = true
    private var permissionTimer: Timer?
    private var refreshQueued = false   // 메인 스레드에서만 사용

    // ── lock으로 보호하는 값 (키 감지 스레드에서도 읽는다) ──
    private let lock = NSLock()
    private var mappings: [Mapping] = []
    private var macrosById: [String: GMacro] = [:]
    private var appsById: [String: GApp] = [:]
    private var appByMacroId: [String: GApp] = [:]
    private var localById: [String: LocalMacro] = [:]
    private var suppressFlag = true
    private var gameOnlyFlag = true
    private var frontApp: FrontApp?
    private var captureCallback: ((UInt16) -> Void)?                    // 키 지정 중
    private var recorder: ((UInt16, Bool, UInt64) -> Void)?             // 내 매크로 녹화 중
    private var paused = false                          // 목록 편집 중에는 매크로를 실행하지 않는다

    // MARK: - 시작 / 종료

    func start() {
        loadSettings()
        localMacros = LocalKeys.load()
        loading = false
        reloadMacros(showError: false)

        agent.onConnectionChange = { [weak self] value in
            guard let self = self else { return }
            if !value { self.resetPlayback() }
            self.connected = value
            self.refreshRows()
        }
        agent.onError = { [weak self] message in self?.showStatus("G Hub 오류: " + message, error: true) }
        agent.start()

        tap.handler = { [weak self] event in self?.handleKey(event) ?? false }

        let workspace = NSWorkspace.shared
        updateFrontApp(workspace.frontmostApplication)
        workspace.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.updateFrontApp(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }

        startTapWhenTrusted(prompt: true)
        if checkUpdates { UpdateChecker.check { [weak self] version, url in self?.update = (version, url) } }
    }

    /// 매크로가 켜진 채로 남지 않게 정리하고, 전송될 시간을 잠깐 준 뒤 done을 부른다.
    func shutdown(_ done: @escaping () -> Void) {
        let pending = lock.sync { mappings.contains { $0.playing || $0.toggledOn } }
        stopAll()
        player.stopAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + (pending ? 0.3 : 0)) {
            self.agent.stop()
            done()
        }
    }

    // MARK: - 권한

    private func startTapWhenTrusted(prompt: Bool) {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) {
            accessibilityGranted = true
            permissionTimer?.invalidate()
            permissionTimer = nil
            if !tap.start() { showStatus("키보드 감지를 시작하지 못했습니다. 앱을 다시 실행해 보세요.", error: true) }
            refreshRows()
            return
        }
        accessibilityGranted = false
        if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                self?.startTapWhenTrusted(prompt: false)
            }
        }
        refreshRows()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - G Hub 매크로

    func reloadMacros(showError: Bool) {
        stopAll()
        do {
            ghubApps = try GHubSettings.load(includeBuiltIn: showBuiltIn)
        } catch {
            ghubApps = []
            if showError {
                let alert = NSAlert()
                alert.messageText = "G Hub 매크로를 읽지 못했습니다."
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
        rebuildApps()
    }

    /// 내 매크로와 G Hub 프로필을 합쳐 목록과 조회용 표를 다시 만든다
    private func rebuildApps() {
        var loaded = ghubApps
        // 내 매크로는 적용 앱별로 묶는다: "내 매크로"(모든 앱), "내 매크로 · 앱 이름"
        var localApps: [GApp] = []
        for macro in localMacros {
            let item = GMacro(id: macro.id, name: macro.name, mode: macro.mode.macroMode, builtIn: false)
            let id = LocalKeys.profileId(for: macro)
            if let index = localApps.firstIndex(where: { $0.id == id }) {
                localApps[index].macros.append(item)
            } else {
                localApps.append(GApp(id: id, name: LocalKeys.profileName(for: macro), isDesktop: false, target: nil, macros: [item]))
            }
        }
        localApps.sort { ($0.id == LocalKeys.appId ? 0 : 1, $0.name) < ($1.id == LocalKeys.appId ? 0 : 1, $1.name) }
        loaded.insert(contentsOf: localApps, at: 0)
        var locals: [String: LocalMacro] = [:]
        for macro in localMacros { locals[macro.id] = macro }

        var byId: [String: GMacro] = [:], appOf: [String: GApp] = [:], appById: [String: GApp] = [:]
        for app in loaded {
            appById[app.id] = app
            for macro in app.macros {
                byId[macro.id] = macro
                appOf[macro.id] = app
            }
        }
        lock.sync {
            macrosById = byId
            appByMacroId = appOf
            appsById = appById
            localById = locals
        }
        apps = loaded
        refreshRows()
    }

    // MARK: - 내 매크로 편집 (메인 스레드)

    func saveLocalMacro(_ macro: LocalMacro) {
        stopAll()
        player.stopAll()
        if let index = localMacros.firstIndex(where: { $0.id == macro.id }) { localMacros[index] = macro }
        else { localMacros.append(macro) }
        LocalKeys.save(localMacros)
        rebuildApps()
    }

    func deleteLocalMacro(_ id: String) {
        stopAll()
        player.stopAll()
        localMacros.removeAll { $0.id == id }
        LocalKeys.save(localMacros)
        rebuildApps()
    }

    /// 매크로 시작/멈춤 요청. 내 매크로는 직접 실행하고, 나머지는 G Hub에 보낸다. 보내지 못했으면 false.
    /// lock을 잡은 상태에서 호출한다.
    @discardableResult
    private func sendLocked(_ macroId: String, _ triggerId: String, start: Bool) -> Bool {
        if let local = localById[macroId] {
            if start { player.start(local, triggerId: triggerId) }
            else { player.stop(triggerId: triggerId, mode: local.mode) }
            return true
        }
        return agent.play(macroId: macroId, triggerId: triggerId, start: start)
    }

    // MARK: - 화면 갱신 (메인 스레드)

    private func scheduleRefresh() {
        DispatchQueue.main.async {
            guard !self.refreshQueued else { return }
            self.refreshQueued = true
            DispatchQueue.main.async {
                self.refreshQueued = false
                self.refreshRows()
            }
        }
    }

    func refreshRows() {
        var running: [String] = []
        let newRows: [Row] = lock.sync {
            mappings.map { m in
                let macro = macrosById[m.macroId]
                let on = m.playing || m.toggledOn
                if on { running.append(macro?.name ?? KeyNames.name(m.keyCode)) }
                return Row(id: m.id, keyName: KeyNames.name(m.keyCode),
                           appName: appByMacroId[m.macroId]?.name ?? "-",
                           macroName: macro?.name ?? "(매크로 없음)",
                           modeText: macro?.mode.text ?? "-",
                           enabled: m.enabled, usable: m.enabled && macro != nil, running: on)
            }
        }
        if rows != newRows { rows = newRows }

        if !accessibilityGranted { showStatus("'손쉬운 사용' 권한을 허용하면 키 입력을 감지합니다.", error: true) }
        else if newRows.isEmpty { showStatus("[추가]를 눌러 트리거 키와 매크로를 연결하세요.", error: false) }
        else if !running.isEmpty { showStatus("실행 중: " + running.joined(separator: ", "), error: false) }
        else { showStatus("등록한 키를 누르면 매크로가 실행됩니다. 여러 키를 동시에 눌러도 됩니다.", error: false) }
    }

    private func showStatus(_ text: String, error: Bool) {
        if statusText != text { statusText = text }
        if statusIsError != error { statusIsError = error }
    }

    private func updateFrontApp(_ app: NSRunningApplication?) {
        let front = app.map {
            FrontApp(bundleId: $0.bundleIdentifier, name: $0.localizedName,
                     bundleName: $0.bundleURL?.lastPathComponent, exeName: $0.executableURL?.lastPathComponent)
        }
        lock.sync { frontApp = front }
    }

    // MARK: - 목록 편집 (메인 스레드)

    func mappingInfo(_ id: UUID) -> (keyCode: UInt16, appId: String, macroId: String)? {
        lock.sync { mappings.first { $0.id == id }.map { ($0.keyCode, $0.appId, $0.macroId) } }
    }

    func keyInUse(_ code: UInt16, except id: UUID?) -> Bool {
        lock.sync { mappings.contains { $0.keyCode == code && $0.id != id } }
    }

    /// existing이 nil이면 새로 추가한다. 추가/수정한 줄의 id를 돌려준다.
    @discardableResult
    func saveMapping(existing: UUID?, keyCode: UInt16, appId: String, macroId: String) -> UUID {
        stopAll()
        let id: UUID = lock.sync {
            let old = mappings.firstIndex { $0.id == existing }
            let updated = Mapping(keyCode: keyCode, appId: appId, macroId: macroId,
                                  enabled: old.map { mappings[$0].enabled } ?? true)
            if let index = old { mappings[index] = updated } else { mappings.append(updated) }
            return updated.id
        }
        save()
        refreshRows()
        return id
    }

    func deleteMapping(_ id: UUID) {
        stopAll()
        lock.sync { mappings.removeAll { $0.id == id } }
        save()
        refreshRows()
    }

    func setEnabled(_ id: UUID, _ value: Bool) {
        lock.sync {
            guard let m = mappings.first(where: { $0.id == id }), m.enabled != value else { return }
            if !value { stopMappingLocked(m) }   // 끄기 전에 돌고 있던 매크로를 멈춘다
            m.enabled = value
        }
        save()
        refreshRows()
    }

    func setPaused(_ value: Bool) {
        if value { stopAll() }
        lock.sync { paused = value }
    }

    /// 다음에 누르는 키를 callback으로 넘긴다 (메인 스레드에서 호출). Esc를 누르면 Esc 키 코드가 넘어간다.
    func beginCapture(_ callback: @escaping (UInt16) -> Void) {
        lock.sync { captureCallback = callback }
    }

    func cancelCapture() {
        lock.sync { captureCallback = nil }
    }

    /// 내 매크로 녹화. 실제 키보드의 누름/뗌을 callback(키 코드, 누름 여부, 시각(나노초))으로 넘긴다 (메인 스레드에서 호출).
    /// 녹화 중에는 누른 키가 이 앱의 버튼 등에 전달되지 않게 막는다 (보조키는 막지 않는다).
    func beginRecording(_ callback: @escaping (UInt16, Bool, UInt64) -> Void) {
        lock.sync { recorder = callback }
    }

    func endRecording() {
        lock.sync { recorder = nil }
    }

    // MARK: - 키 입력 (탭 스레드)

    /// true를 돌려주면 그 키 입력을 다른 프로그램에 전달하지 않는다.
    private func handleKey(_ e: KeyTap.Event) -> Bool {
        // 다른 프로그램이 보낸 가상 입력(G Hub 매크로와 내 매크로 입력 포함)은 무시한다
        if e.injected { return false }
        lock.lock()
        if let callback = captureCallback {
            // 키 지정 중: 누른 키를 넘기고, 이 앱의 버튼 등에 전달되지 않게 막는다 (보조키는 막지 않는다)
            if e.down {
                captureCallback = nil
                lock.unlock()
                DispatchQueue.main.async { callback(e.keyCode) }
            } else {
                lock.unlock()
            }
            return !e.isModifier
        }
        if let record = recorder {
            lock.unlock()
            // 키를 누르고 있어서 들어오는 반복 입력은 기록하지 않는다
            if !e.isRepeat { DispatchQueue.main.async { record(e.keyCode, e.down, e.timestamp) } }
            return !e.isModifier
        }
        guard !paused, let m = findMappingLocked(e.keyCode, down: e.down) else {
            lock.unlock()
            return false
        }
        var failed = false
        if e.down { failed = !triggerDownLocked(m) } else { triggerUpLocked(m) }
        // 보조키는 매크로가 내보내는 키와 겹칠 수 있어서 막지 않는다
        let swallow = suppressFlag && !e.isModifier
        lock.unlock()

        if failed { DispatchQueue.main.async { self.showStatus("G Hub에 연결되지 않아 실행할 수 없습니다.", error: true) } }
        else { scheduleRefresh() }
        return swallow
    }

    /// 키를 눌렀을 때/뗐을 때 처리할 매핑. 없으면 nil (그 키는 평소처럼 동작한다).
    private func findMappingLocked(_ code: UInt16, down: Bool) -> Mapping? {
        // 매크로를 실행 중인 키라면, 그 사이 다른 앱으로 바뀌었어도 떼는 입력까지 받아서 매크로를 멈춘다
        if let m = mappings.first(where: { $0.keyCode == code && $0.held }) { return m }
        guard down, let m = mappings.first(where: { $0.keyCode == code && $0.enabled }) else { return nil }
        return isActiveLocked(m) ? m : nil
    }

    /// 게임 프로필의 매크로는 그 게임이 맨 앞에 있을 때만 쓴다.
    /// 데스크톱 프로필처럼 G Hub에 맥 앱 경로가 없는 프로필은 항상 쓴다.
    /// 내 매크로는 정해 둔 앱이 맨 앞에 있을 때만 쓴다 (설정과 상관없이 항상).
    private func isActiveLocked(_ m: Mapping) -> Bool {
        if let local = localById[m.macroId] { return local.allows(frontApp) }
        guard gameOnlyFlag, let target = appsById[m.appId]?.target else { return true }
        return target.matches(frontApp)
    }

    /// 보내지 못했으면 false
    private func triggerDownLocked(_ m: Mapping) -> Bool {
        guard let macro = macrosById[m.macroId] else { return true }
        if m.held { return true }   // 키를 누르고 있으면 반복 입력이 들어오므로 무시
        m.held = true
        let sent = sendLocked(macro.id, m.triggerId, start: true)
        if sent {
            m.playing = true
            if macro.mode == .toggle { m.toggledOn.toggle() }
        }
        return sent
    }

    private func triggerUpLocked(_ m: Mapping) {
        guard m.held else { return }
        m.held = false
        guard m.playing else { return }
        sendLocked(m.macroId, m.triggerId, start: false)
        m.playing = false
    }

    // MARK: - 정리

    /// 실행 중인 매크로를 모두 멈춘다. 켜져 있는 토글형 매크로는 한 번 더 눌러서 끈다.
    func stopAll() {
        lock.sync { mappings.forEach(stopMappingLocked) }
        scheduleRefresh()
    }

    private func stopMappingLocked(_ m: Mapping) {
        if m.held {
            m.held = false
            if m.playing { sendLocked(m.macroId, m.triggerId, start: false) }
            m.playing = false
        }
        if m.toggledOn {
            sendLocked(m.macroId, m.triggerId, start: true)
            sendLocked(m.macroId, m.triggerId, start: false)
            m.toggledOn = false
        }
    }

    private func resetPlayback() {
        lock.sync {
            for m in mappings {
                m.held = false
                m.playing = false
                m.toggledOn = false
            }
        }
    }

    // MARK: - 설정 저장
    // 매핑은 "키 코드|게임 프로필 ID|매크로 ID|사용 여부(1/0)" 형식의 문자열 배열로 저장한다.

    private let defaults = UserDefaults.standard

    private func loadSettings() {
        if defaults.object(forKey: "suppress") != nil { suppress = defaults.bool(forKey: "suppress") }
        if defaults.object(forKey: "gameOnly") != nil { gameOnly = defaults.bool(forKey: "gameOnly") }
        if defaults.object(forKey: "updateCheck") != nil { checkUpdates = defaults.bool(forKey: "updateCheck") }
        showBuiltIn = defaults.bool(forKey: "showBuiltIn")

        var loaded: [Mapping] = []
        for line in defaults.stringArray(forKey: "mappings") ?? [] {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, let code = UInt16(parts[0]), !parts[2].isEmpty,
                  !loaded.contains(where: { $0.keyCode == code }) else { continue }
            loaded.append(Mapping(keyCode: code, appId: parts[1], macroId: parts[2], enabled: parts.count < 4 || parts[3] != "0"))
        }
        lock.sync {
            mappings = loaded
            suppressFlag = suppress
            gameOnlyFlag = gameOnly
        }
    }

    private func save() {
        let lines = lock.sync { mappings.map { "\($0.keyCode)|\($0.appId)|\($0.macroId)|\($0.enabled ? "1" : "0")" } }
        defaults.set(lines, forKey: "mappings")
        defaults.set(suppress, forKey: "suppress")
        defaults.set(gameOnly, forKey: "gameOnly")
        defaults.set(checkUpdates, forKey: "updateCheck")
        defaults.set(showBuiltIn, forKey: "showBuiltIn")
    }
}

// GitHub에서 최신 릴리스 버전 번호만 확인한다. 다운로드나 설치는 하지 않는다.
enum UpdateChecker {
    static func check(_ found: @escaping (String, URL) -> Void) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Engine.repo)/releases/latest")!)
        request.setValue("GHubKeyboard-mac/\(Engine.version)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 5
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data,
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let tag = obj["tag_name"] as? String else { return }
            let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            guard isNewer(latest, than: Engine.version) else { return }
            // 이 저장소의 릴리스 페이지 주소일 때만 쓴다 (조작된 응답으로 엉뚱한 주소가 열리지 않게)
            var url = Engine.repoURL.appendingPathComponent("releases/latest")
            let prefix = Engine.repoURL.absoluteString + "/releases/tag/"
            if let page = obj["html_url"] as? String, page.hasPrefix(prefix),
               page.dropFirst(prefix.count).allSatisfy({ $0.isLetter || $0.isNumber || "._-".contains($0) }),
               let pageURL = URL(string: page) {
                url = pageURL
            }
            DispatchQueue.main.async { found(latest, url) }
        }.resume()
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) }, pb = b.split(separator: ".").map { Int($0) }
        guard !pa.isEmpty, pa.allSatisfy({ $0 != nil }) else { return false }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i]! : 0, y = i < pb.count ? (pb[i] ?? 0) : 0
            if x != y { return x > y }
        }
        return false
    }
}
