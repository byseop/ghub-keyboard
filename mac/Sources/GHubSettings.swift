// G Hub 설정 파일(~/Library/Application Support/lghub/settings.db)에서 게임 프로필별 매크로 목록을 읽는다.
// 파일은 읽기 전용으로만 연다.

import Foundation
import SQLite3

enum MacroMode {
    case once, held, toggle, pressRelease

    var text: String {
        switch self {
        case .held: return "누르는 동안 반복"
        case .toggle: return "토글"
        case .pressRelease: return "누를 때/뗄 때"
        case .once: return "한 번 실행"
        }
    }

    var longText: String {
        switch self {
        case .held: return "종류: 누르고 있는 동안 반복"
        case .toggle: return "종류: 토글 (한 번 누르면 켜지고, 다시 누르면 꺼짐)"
        case .pressRelease: return "종류: 누를 때 / 뗄 때 실행"
        case .once: return "종류: 한 번 실행"
        }
    }
}

struct GMacro: Identifiable, Hashable {
    let id: String
    let name: String
    let mode: MacroMode
    let builtIn: Bool   // G Hub에 기본으로 들어 있는 매크로 (Copy, Paste 등)
}

// 맨 앞에 있는 앱
struct FrontApp {
    var bundleId: String?     // 예: com.example.MyGame
    var name: String?         // 예: MyGame (화면에 보이는 이름)
    var bundleName: String?   // 예: MyGame.app
    var exeName: String?      // 예: MyGame
}

// G Hub 게임 프로필이 가리키는 맥 앱. 경로가 없거나 맥 경로가 아니면(Windows의 .exe 등) nil.
struct GameTarget: Hashable {
    let bundleName: String?
    let exeName: String?

    init?(path: String?) {
        guard let path = path, path.hasPrefix("/") else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        if let bundle = parts.last(where: { $0.lowercased().hasSuffix(".app") }) {
            bundleName = bundle
            exeName = nil
        } else if let last = parts.last, !last.isEmpty {
            bundleName = nil
            exeName = last
        } else {
            return nil
        }
    }

    func matches(_ front: FrontApp?) -> Bool {
        guard let front = front else { return false }
        if let bundle = bundleName {
            return front.bundleName?.caseInsensitiveCompare(bundle) == .orderedSame
        }
        if let exe = exeName {
            return front.exeName?.caseInsensitiveCompare(exe) == .orderedSame
        }
        return false
    }
}

struct GApp: Identifiable, Hashable {
    let id: String
    let name: String
    let isDesktop: Bool
    let target: GameTarget?   // nil이면 어느 앱이 앞에 있든 실행한다
    var macros: [GMacro]
}

enum GHubSettingsError: LocalizedError {
    case notFound, cannotOpen, badFormat, empty

    var errorDescription: String? {
        switch self {
        case .notFound: return "G Hub 설정 파일을 찾을 수 없습니다."
        case .cannotOpen: return "G Hub 설정 파일을 열 수 없습니다."
        case .badFormat: return "G Hub 설정 파일 형식이 예상과 다릅니다."
        case .empty: return "G Hub 설정이 비어 있습니다."
        }
    }
}

enum GHubSettings {
    static var path: String {
        NSHomeDirectory() + "/Library/Application Support/lghub/settings.db"
    }

    static func load(includeBuiltIn: Bool) throws -> [GApp] {
        guard FileManager.default.fileExists(atPath: path) else { throw GHubSettingsError.notFound }
        let data = try readJson(path)
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw GHubSettingsError.badFormat
        }

        var apps: [String: GApp] = [:]
        for a in items(root, "applications", "applications") {
            guard let id = a["applicationId"] as? String else { continue }
            let rawName = a["name"] as? String ?? id
            let desktop = rawName == "APPLICATION_NAME_DESKTOP"
            apps[id] = GApp(id: id, name: desktop ? "데스크톱 (기본)" : rawName, isDesktop: desktop,
                            target: GameTarget(path: a["applicationPath"] as? String), macros: [])
        }

        for card in items(root, "cards", "cards") {
            guard card["attribute"] as? String == "MACRO_PLAYBACK" else { continue }
            let builtIn = card["readOnly"] as? Bool == true
            if builtIn && !includeBuiltIn { continue }
            guard let macro = card["macro"] as? [String: Any], macro["type"] as? String != "ACTION" else { continue }
            // 삭제된 게임의 매크로처럼 프로필이 없는 매크로는 뺀다
            guard let id = card["id"] as? String, let name = card["name"] as? String,
                  let appId = card["applicationId"] as? String, apps[appId] != nil else { continue }
            apps[appId]!.macros.append(GMacro(id: id, name: name, mode: detectMode(macro), builtIn: builtIn))
        }

        return apps.values
            .filter { !$0.macros.isEmpty }
            .map { app in
                var app = app
                // 직접 만든 매크로를 기본 매크로보다 위에 둔다
                app.macros.sort { ($0.builtIn ? 1 : 0, $0.name) < ($1.builtIn ? 1 : 0, $1.name) }
                return app
            }
            .sorted { ($0.isDesktop ? 0 : 1, $0.name) < ($1.isDesktop ? 0 : 1, $1.name) }
    }

    private static func detectMode(_ macro: [String: Any]) -> MacroMode {
        guard let seq = macro["sequence"] as? [String: Any] else { return .once }
        if hasComponents(seq, "heldSequence") { return .held }
        if hasComponents(seq, "toggleSequence") { return .toggle }
        if hasComponents(seq, "pressSequence") || hasComponents(seq, "releaseSequence") { return .pressRelease }
        return .once
    }

    private static func hasComponents(_ seq: [String: Any], _ key: String) -> Bool {
        guard let part = seq[key] as? [String: Any], let list = part["components"] as? [Any] else { return false }
        return !list.isEmpty
    }

    private static func items(_ root: [String: Any], _ a: String, _ b: String) -> [[String: Any]] {
        guard let outer = root[a] as? [String: Any], let list = outer[b] as? [Any] else { return [] }
        return list.compactMap { $0 as? [String: Any] }
    }

    private static func readJson(_ file: String) throws -> Data {
        var db: OpaquePointer?
        guard sqlite3_open_v2(file, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            throw GHubSettingsError.cannotOpen
        }
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "select file from data order by _id desc limit 1", -1, &stmt, nil) == SQLITE_OK else {
            throw GHubSettingsError.badFormat
        }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW else { throw GHubSettingsError.empty }
        let length = Int(sqlite3_column_bytes(stmt, 0))
        guard length > 0, let blob = sqlite3_column_blob(stmt, 0) else { throw GHubSettingsError.empty }
        return Data(bytes: blob, count: length)
    }
}
