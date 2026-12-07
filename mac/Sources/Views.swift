import AppKit
import SwiftUI

struct MainView: View {
    @EnvironmentObject var engine: Engine
    @State private var selection: UUID?
    @State private var editor: EditorRequest?
    @State private var showLibrary = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !engine.accessibilityGranted { permissionBanner }

            Table(engine.rows, selection: $selection) {
                TableColumn("사용") { (row: Row) in
                    Toggle("", isOn: Binding(get: { row.enabled }, set: { engine.setEnabled(row.id, $0) }))
                        .labelsHidden()
                }
                .width(34)
                TableColumn("트리거 키") { (row: Row) in cell(row.keyName, row) }.width(min: 70, ideal: 90)
                TableColumn("게임 프로필") { (row: Row) in cell(row.appName, row) }.width(min: 70, ideal: 100)
                TableColumn("매크로") { (row: Row) in cell(row.macroName, row) }.width(min: 80, ideal: 130)
                TableColumn("종류") { (row: Row) in cell(row.modeText, row) }.width(min: 70, ideal: 100)
                TableColumn("상태") { (row: Row) in
                    Text(row.stateText)
                        .foregroundColor(row.running ? .green : row.usable ? .primary : .secondary)
                }
                .width(52)
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let id = ids.first {
                    Button("수정") { edit(id) }
                    Button("삭제") { engine.deleteMapping(id) }
                }
            } primaryAction: { ids in
                if let id = ids.first { edit(id) }
            }
            .onDeleteCommand { if let id = selection { engine.deleteMapping(id) } }
            .frame(minHeight: 180)

            HStack {
                Button("추가") { edit(nil) }
                Button("수정") { if let id = selection { edit(id) } }.disabled(selection == nil)
                Button("삭제") { if let id = selection { engine.deleteMapping(id) } }.disabled(selection == nil)
                Spacer()
                Button("내 매크로…") { showLibrary = true }
                Button("새로고침") { engine.reloadMacros(showError: true) }
            }
            .sheet(isPresented: $showLibrary) {
                MacroLibraryView().environmentObject(engine)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("트리거 키의 원래 입력 막기 (⌘ ⇧ ⌥ ⌃ fn은 항상 전달)", isOn: $engine.suppress)
                Toggle("게임 프로필의 매크로는 그 게임이 앞에 있을 때만 실행 (데스크톱은 항상)", isOn: $engine.gameOnly)
                Toggle("G HUB 기본 매크로도 목록에 보이기 (Copy, Paste 등)", isOn: $engine.showBuiltIn)
                Toggle("시작할 때 새 버전 확인", isOn: $engine.checkUpdates)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(engine.connected ? "● G Hub 연결됨" : "● G Hub에 연결하는 중... (G Hub가 켜져 있는지 확인하세요)")
                    .foregroundColor(engine.connected ? .green : .orange)
                Text(engine.statusText)
                    .foregroundColor(engine.statusIsError ? .orange : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Link("지금 할인 중인 스팀 게임 보기 → gamer4.info", destination: Engine.siteURL)
                    Link("v\(Engine.version) · GitHub", destination: Engine.repoURL)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if let update = engine.update {
                    Link("새 버전 v\(update.version) 있음 →", destination: update.url)
                }
            }
            .font(.callout)
        }
        .padding(20)
        .frame(minWidth: 660, minHeight: 540)
        .sheet(item: $editor) { request in
            MappingEditor(request: request) { id in selection = id }
                .environmentObject(engine)
        }
    }

    private var permissionBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("키 입력을 감지하려면 '손쉬운 사용' 권한이 필요합니다.").bold()
                Text("시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 G Hub Keyboard를 켜 주세요. 켜면 바로 동작합니다.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // 서명이 없는 앱이라 업데이트하면 macOS가 다른 앱으로 보고, 예전 항목은 켜져 있어도 적용되지 않는다
                Text("이미 켜져 있는데도 이 안내가 보이면, 목록에서 G Hub Keyboard를 선택해 [−]로 지운 뒤 앱을 다시 실행하세요. (앱을 업데이트하면 생기는 일입니다)")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("설정 열기") { engine.openAccessibilitySettings() }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
    }

    private func cell(_ text: String, _ row: Row) -> some View {
        Text(text).foregroundColor(row.usable ? .primary : .secondary).lineLimit(1)
    }

    private func edit(_ id: UUID?) {
        guard !engine.apps.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "고를 수 있는 매크로가 없습니다."
            alert.informativeText = "[내 매크로…]에서 매크로를 직접 만들거나, G Hub에서 매크로를 만든 뒤 [새로고침]을 누르세요."
            alert.runModal()
            return
        }
        editor = EditorRequest(existing: id)
    }
}

struct EditorRequest: Identifiable {
    let id = UUID()
    let existing: UUID?
}

// 트리거 키와 매크로를 고르는 창
struct MappingEditor: View {
    @EnvironmentObject var engine: Engine
    @Environment(\.dismiss) private var dismiss

    let request: EditorRequest
    let onSaved: (UUID) -> Void

    @State private var appId = ""
    @State private var macroId = ""
    @State private var keyCode: UInt16?
    @State private var capturing = false
    @State private var alertText: String?
    @State private var prepared = false

    private var selectedApp: GApp? { engine.apps.first { $0.id == appId } }
    private var selectedMacro: GMacro? { selectedApp?.macros.first { $0.id == macroId } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(request.existing == nil ? "매크로 추가" : "매크로 수정").font(.headline)

            Form {
                Picker("게임 프로필", selection: $appId) {
                    ForEach(engine.apps) { Text($0.name).tag($0.id) }
                }
                Picker("매크로", selection: $macroId) {
                    ForEach(selectedApp?.macros ?? []) { macro in
                        Text(macro.builtIn ? "\(macro.name) (기본)" : macro.name).tag(macro.id)
                    }
                }
                Text(selectedMacro?.mode.longText ?? " ").foregroundColor(.secondary).font(.callout)
            }
            .onChange(of: appId) { _ in
                if selectedApp?.macros.contains(where: { $0.id == macroId }) != true {
                    macroId = selectedApp?.macros.first?.id ?? ""
                }
            }

            HStack {
                Text(capturing ? "새 키를 누르세요 (Esc: 취소)" : "트리거 키: " + (keyCode.map(KeyNames.name) ?? "(지정 안 됨)"))
                    .font(.title3.bold())
                    .foregroundColor(capturing ? .accentColor : .primary)
                Spacer()
                Button("키 지정") { startCapture() }.disabled(capturing)
            }

            HStack {
                Spacer()
                Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("확인") { confirm() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear(perform: prepare)
        .onDisappear {
            engine.cancelCapture()
            engine.setPaused(false)
        }
        .alert(alertText ?? "", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("확인", role: .cancel) {}
        }
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        engine.setPaused(true)
        // 기존 매핑의 게임 프로필/매크로를 선택해 둔다
        let info = request.existing.flatMap(engine.mappingInfo)
        keyCode = info?.keyCode
        let app = info.flatMap { i in engine.apps.first { $0.macros.contains { $0.id == i.macroId } } ?? engine.apps.first { $0.id == i.appId } }
            ?? engine.apps.first
        appId = app?.id ?? ""
        macroId = app?.macros.first { $0.id == info?.macroId }?.id ?? app?.macros.first?.id ?? ""
    }

    private func startCapture() {
        capturing = true
        engine.beginCapture { code in
            capturing = false
            guard code != KeyNames.escape else { return }
            if engine.keyInUse(code, except: request.existing) {
                alertText = "\(KeyNames.name(code)) 키는 이미 다른 매크로에 쓰고 있습니다."
            } else {
                keyCode = code
            }
        }
    }

    private func confirm() {
        guard let macro = selectedMacro else { alertText = "매크로를 고르세요."; return }
        guard let code = keyCode else { alertText = "[키 지정]을 눌러 트리거 키를 정하세요."; return }
        if engine.keyInUse(code, except: request.existing) {
            alertText = "\(KeyNames.name(code)) 키는 이미 다른 매크로에 쓰고 있습니다."
            return
        }
        let id = engine.saveMapping(existing: request.existing, keyCode: code, appId: appId, macroId: macro.id)
        onSaved(id)
        dismiss()
    }
}
