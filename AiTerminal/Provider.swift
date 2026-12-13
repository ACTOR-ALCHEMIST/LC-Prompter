#if os(macOS)
import Foundation
import Darwin

nonisolated struct PromptError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

nonisolated struct Provider {
    static let recommendedModel = "gpt-6.1-terra"
    static let deepSeekFlash = "deepseek-flash"
    let endpoint: URL
    let model: String
    let deepSeekThinking: Bool

    var isOfficialOpenAI: Bool {
        endpoint.host?.lowercased() == "api.openai.com" && (endpoint.port ?? 443) == 443
            && endpoint.path == "/v1/chat/completions"
    }

    var usesDeepSeekFlash: Bool {
        model == Self.deepSeekFlash && endpoint.host?.lowercased() == "api.deepseek.com"
            && (endpoint.port ?? 443) == 443
            && ["/chat/completions", "/v1/chat/completions"].contains(endpoint.path)
    }

    init(address: String, model: String, deepSeekThinking: Bool = false) throws {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.fragment == nil, parts.query == nil, var url = parts.url else {
            throw PromptError("请填写 HTTPS API 地址，例如 https://api.openai.com/v1。")
        }
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw PromptError("请填写支持图片输入的模型名称。") }
        if (url.path.isEmpty || url.path == "/") && host.lowercased() != "api.deepseek.com" {
            url.appendPathComponent("v1")
        }
        if url.pathComponents.suffix(2) != ["chat", "completions"] {
            url.appendPathComponent("chat/completions")
        } else if url.hasDirectoryPath {
            url = url.deletingLastPathComponent().appendingPathComponent("completions", isDirectory: false)
        }
        self.endpoint = url
        self.model = model
        self.deepSeekThinking = deepSeekThinking
    }
}

struct ProviderPreferences: Codable, Equatable {
    var address: String {
        didSet {
            if Self.origin(of: oldValue) != Self.origin(of: address) { key = "" }
        }
    }
    var model: String
    var key: String
    // Absent in earlier settings files. Flash otherwise defaults to high-effort thinking.
    private var deepSeekThinking: Bool?
    // A recording session is never restored from preferences.
    private var speechKey: String?
    private var workspace: String?
    private var minutes: Int?
    var bailianKey: String {
        get { speechKey ?? "" }
        set { speechKey = newValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    var workspaceID: String {
        get { workspace ?? "" }
        set { workspace = newValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    var historyMinutes: Int {
        get { min(5, max(1, minutes ?? 3)) }
        set { minutes = min(5, max(1, newValue)) }
    }
    var thinkingEnabled: Bool {
        get { deepSeekThinking ?? false }
        set { deepSeekThinking = newValue }
    }

    func makeProvider() throws -> Provider {
        try Provider(address: address, model: model, deepSeekThinking: thinkingEnabled)
    }

    // Retain v1.1 primary/alternate bindings for older builds sharing this file.
    private var shortcuts: [String: [String: KeyChord]]?
    private var overlayShortcuts: ShortcutPreferences?
    var keyBindings: ShortcutPreferences {
        get { overlayShortcuts ?? ShortcutPreferences() }
        set { overlayShortcuts = newValue }
    }
    // v1.0 files lack this field. A later explicit choice of the old model must persist.
    private var preferencesVersion: Int? = 2

    static var initial: Self {
        let defaults = UserDefaults.standard
        return Self(address: defaults.string(forKey: "provider.address") ?? "https://api.openai.com/v1",
                    model: defaults.string(forKey: "provider.model") ?? "gpt-4o-mini", key: "").upgradingLegacyDefault()
    }

    private func upgradingLegacyDefault() -> Self {
        var settings = self
        settings.preferencesVersion = 2
        if model == "gpt-4o-mini", let provider = try? Provider(address: address, model: model), provider.isOfficialOpenAI {
            settings.model = Provider.recommendedModel
        }
        return settings
    }

    static var fileURL: URL {
        URL.applicationSupportDirectory
            .appending(component: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName)
            .appending(component: "provider.json")
    }

    static func load(from file: URL = fileURL) throws -> Self {
        do {
            let settings = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
            return settings.preferencesVersion == nil ? settings.upgradingLegacyDefault() : settings
        } catch CocoaError.fileReadNoSuchFile {
            return initial
        }
    }

    func save(to file: URL = fileURL) throws -> Self {
        let provider = try makeProvider()
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard [key, bailianKey, workspaceID].allSatisfy({ $0.rangeOfCharacter(from: invalid) == nil }) else {
            throw PromptError("API Key 中含有空格或换行，请检查后再保存。")
        }
        var settings = self
        settings.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.model = provider.model
        settings.key = key
        settings.preferencesVersion = 2
        let directory = file.deletingLastPathComponent()
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temporary = directory.appending(component: UUID().uuidString)
        defer { try? manager.removeItem(at: temporary) }
        let data = try JSONEncoder().encode(settings)
        guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, file.path) == 0 else {
            throw PromptError("无法保存本地设置，请重试。")
        }
        return settings
    }

    private static func origin(of address: String) -> String? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: text), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return "https://\(host.lowercased()):\(url.port ?? 443)"
    }
}
#endif
