// 내 매크로 목록과 편집 창

import AppKit
import SwiftUI

struct MacroLibraryView: View {
    @EnvironmentObject var engine: Engine
    @Environment(\.dismiss) private var dismiss
    @State private var selection: String?
    @State private var editing: LocalMacroRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("내 매크로").font(.headline)
            Text("G Hub 없이 이 앱이 직접 키를 입력하는 매크로입니다. 만든 매크로는 [추가] 창의 '\(LocalKeys.appName)' 프로필에서 고를 수 있습니다. 적용할 앱을 정하면 그 앱이 맨 앞에 있을 때만 실행됩니다.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            List(engine.localMacros, selection: $selection) { macro in
                HStack {
                    Text(macro.name)
                    Spacer()
                    Text(macro.appName ?? macro.appBundleId ?? "모든 앱").foregroundColor(.secondary)
                    Text(macro.mode.macroMode.text).foregroundColor(.secondary)
                    Text("\(macro.steps.count)단계").foregroundColor(.secondary)
                }
                .tag(macro.id)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { editing = LocalMacroRequest(macro: macro) }
            }
            .frame(minHeight: 180)
            .overlay {
                if engine.localMacros.isEmpty {
                    Text("[새 매크로]를 눌러 만들어 보세요.").foregroundColor(.secondary)
                }
            }

            HStack {
                Button("새 매크로") { editing = LocalMacroRequest(macro: nil) }
                Button("수정") { if let macro = selectedMacro { editing = LocalMacroRequest(macro: macro) } }
                    .disabled(selectedMacro == nil)
                Button("삭제") { if let id = selection { engine.deleteLocalMacro(id); selection = nil } }
                    .disabled(selectedMacro == nil)
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear { engine.setPaused(true) }
        .onDisappear { engine.setPaused(false) }
        .sheet(item: $editing) { request in
            LocalMacroEditor(original: request.macro) { saved in selection = saved.id }
                .environmentObject(engine)
        }
    }

    private var selectedMacro: LocalMacro? { engine.localMacros.first { $0.id == selection } }
}

struct LocalMacroRequest: Identifiable {
    let id = UUID()
    let macro: LocalMacro?
}

// G Hub 매크로 편집처럼 키 누름 / 키 뗌 / 딜레이를 순서대로 만든다.
// 녹화하면 실제로 누른 키와 그 사이의 딜레이가 그대로 들어간다.
struct LocalMacroEditor: View {
    @EnvironmentObject var engine: Engine
    @Environment(\.dismiss) private var dismiss

    let original: LocalMacro?
    let onSaved: (LocalMacro) -> Void

    @State private var name = ""
    @State private var mode: LocalMode = .once
    @State private var steps: [EditableStep] = []
    @State private var selection: UUID?
    @State private var delayDraft = 50
    @State private var recordDelays = true
    @State private var recording = false
    @State private var lastRecorded: UInt64?
    @State private var capturing: CaptureKind?
    @State private var alertText: String?
    @State private var prepared = false
    @State private var appChoice = ""               // "" = 모든 앱, 그 밖에는 AppOption.id
    @State private var appOptions: [AppOption] = []
    @State private var lastAppChoice = ""           // "다른 앱 선택…"을 취소하면 되돌릴 값

    struct AppOption: Identifiable, Hashable {
        let bundleId: String?
        let name: String
        var id: String { bundleId ?? "name:" + name }
    }

    private static let otherAppTag = "\u{1}other"

    struct EditableStep: Identifiable, Equatable {
        let id = UUID()
        var step: MacroStep
    }

    enum CaptureKind { case down, up }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(original == nil ? "새 매크로" : "매크로 수정").font(.headline)

            Form {
                TextField("이름", text: $name)
                Picker("종류", selection: $mode) {
                    ForEach(LocalMode.allCases) { Text($0.label).tag($0) }
                }
                Picker("적용할 앱", selection: $appChoice) {
                    Text("모든 앱").tag("")
                    if !appOptions.isEmpty { Divider() }
                    ForEach(appOptions) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("다른 앱 선택…").tag(Self.otherAppTag)
                }
                .onChange(of: appChoice) { value in
                    if value == Self.otherAppTag { chooseOtherApp() } else { lastAppChoice = value }
                }
                Text(appChoice.isEmpty ? "어느 앱이 앞에 있든 실행합니다." : "이 앱이 맨 앞에 있을 때만 실행합니다. 다른 앱에서는 트리거 키가 평소처럼 입력됩니다.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Button(recording ? "■ 녹화 중지" : "● 녹화") { recording ? stopRecording() : startRecording() }
                    .disabled(capturing != nil)
                Toggle("실제 딜레이 기록", isOn: $recordDelays).disabled(recording)
                Spacer()
                if recording {
                    Text("녹화 중: 키를 누르세요").foregroundColor(.red)
                } else if capturing != nil {
                    Text("\(capturing == .down ? "누를" : "뗄") 키를 누르세요 (Esc: 취소)").foregroundColor(.accentColor)
                }
            }

            List(selection: $selection) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, item in
                    Text("\(index + 1). \(item.step.description)")
                        .foregroundColor(item.step.isWait ? .secondary : .primary)
                        .tag(item.id)
                }
                .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
            }
            .frame(minHeight: 200)
            .overlay {
                if steps.isEmpty {
                    Text("[● 녹화]를 누르고 키를 치거나, 아래에서 하나씩 추가하세요.").foregroundColor(.secondary)
                }
            }
            .onDeleteCommand(perform: deleteSelected)

            HStack {
                Button("위로") { move(-1) }.disabled(selectedIndex.map { $0 == 0 } ?? true)
                Button("아래로") { move(1) }.disabled(selectedIndex.map { $0 == steps.count - 1 } ?? true)
                Button("삭제", action: deleteSelected).disabled(selectedIndex == nil)
                Button("모두 지우기") { steps.removeAll(); selection = nil }.disabled(steps.isEmpty || recording)
                Spacer()
                if let index = selectedIndex, case .wait(let ms) = steps[index].step {
                    Text("선택한 딜레이")
                    TextField("", value: Binding(
                        get: { ms },
                        set: { value in
                            if let i = steps.firstIndex(where: { $0.id == steps[index].id }) {
                                steps[i].step = .wait(Self.clampDelay(value))
                            }
                        }), format: .number)
                        .frame(width: 60)
                    Text("ms")
                }
            }

            GroupBox {
                HStack {
                    Button("키 누름 추가") { capture(.down) }
                    Button("키 뗌 추가") { capture(.up) }
                    Divider().frame(height: 18)
                    TextField("", value: $delayDraft, format: .number).frame(width: 60)
                    Text("ms")
                    Button("딜레이 추가") { append(.wait(Self.clampDelay(delayDraft))) }
                    Button("모든 딜레이 바꾸기") { setAllDelays(Self.clampDelay(delayDraft)) }
                        .disabled(!steps.contains { $0.step.isWait })
                }
                .disabled(recording || capturing != nil)
                .padding(4)
            }
            Text("'실제 딜레이 기록'을 끄고 녹화하면 키 사이에 위의 ms 값이 딜레이로 들어갑니다.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack {
                Spacer()
                Button("취소") { dismiss() }.keyboardShortcut(.cancelAction).disabled(recording)
                Button("저장", action: save).keyboardShortcut(.defaultAction).disabled(recording)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear(perform: prepare)
        .onDisappear {
            engine.endRecording()
            engine.cancelCapture()
        }
        .alert(alertText ?? "", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("확인", role: .cancel) {}
        }
    }

    private static func clampDelay(_ ms: Int) -> Int { min(max(ms, 0), 60_000) }

    private var selectedIndex: Int? { steps.firstIndex { $0.id == selection } }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        // 지금 켜져 있는 앱 (Dock에 보이는 앱만)
        var options: [AppOption] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard app.bundleIdentifier != Bundle.main.bundleIdentifier else { continue }
            let option = AppOption(bundleId: app.bundleIdentifier, name: app.localizedName ?? app.bundleIdentifier ?? "?")
            if !options.contains(option) { options.append(option) }
        }
        if let macro = original {
            name = macro.name
            mode = macro.mode
            steps = macro.steps.map { EditableStep(step: $0) }
            if macro.appBundleId != nil || macro.appName != nil {
                let saved = AppOption(bundleId: macro.appBundleId, name: macro.appName ?? macro.appBundleId ?? "?")
                if !options.contains(where: { $0.id == saved.id }) { options.append(saved) }
                appChoice = saved.id
                lastAppChoice = saved.id
            }
        }
        appOptions = options.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Finder에서 .app을 골라 적용할 앱으로 정한다
    private func chooseOtherApp() {
        let previous = lastAppChoice
        let panel = NSOpenPanel()
        panel.title = "적용할 앱 선택"
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else {
            DispatchQueue.main.async { appChoice = previous }
            return
        }
        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let option = AppOption(bundleId: bundle?.bundleIdentifier, name: name)
        if !appOptions.contains(where: { $0.id == option.id }) { appOptions.append(option) }
        DispatchQueue.main.async { appChoice = option.id }
    }

    /// 고른 단계 뒤에 넣는다 (고른 게 없으면 맨 끝)
    private func append(_ step: MacroStep) {
        let item = EditableStep(step: step)
        if let index = selectedIndex { steps.insert(item, at: index + 1) } else { steps.append(item) }
        selection = item.id
    }

    private func move(_ offset: Int) {
        guard let index = selectedIndex else { return }
        let target = index + offset
        guard steps.indices.contains(target) else { return }
        steps.swapAt(index, target)
    }

    private func deleteSelected() {
        guard let index = selectedIndex else { return }
        steps.remove(at: index)
        selection = steps.indices.contains(index) ? steps[index].id : steps.last?.id
    }

    private func setAllDelays(_ ms: Int) {
        for i in steps.indices where steps[i].step.isWait { steps[i].step = .wait(ms) }
    }

    private func capture(_ kind: CaptureKind) {
        capturing = kind
        engine.beginCapture { code in
            capturing = nil
            guard code != KeyNames.escape else { return }
            append(kind == .down ? .down(code) : .up(code))
        }
    }

    private func startRecording() {
        lastRecorded = nil
        recording = true
        engine.beginRecording { code, down, timestamp in
            guard recording else { return }
            if let last = lastRecorded {
                let ms = recordDelays ? Int((Double(timestamp &- last) / 1_000_000).rounded()) : Self.clampDelay(delayDraft)
                if ms > 0 { append(.wait(Self.clampDelay(ms))) }
            }
            lastRecorded = timestamp
            append(down ? .down(code) : .up(code))
        }
    }

    private func stopRecording() {
        engine.endRecording()
        recording = false
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { alertText = "이름을 입력하세요."; return }
        guard steps.contains(where: { !$0.step.isWait }) else { alertText = "키 누름이나 키 뗌을 하나 이상 넣으세요."; return }
        var macro = original ?? LocalMacro(name: trimmed, mode: mode, steps: [])
        macro.name = trimmed
        macro.mode = mode
        macro.steps = steps.map(\.step)
        let app = appOptions.first { $0.id == appChoice }
        macro.appBundleId = app?.bundleId
        macro.appName = app?.name
        engine.saveLocalMacro(macro)
        onSaved(macro)
        dismiss()
    }
}
