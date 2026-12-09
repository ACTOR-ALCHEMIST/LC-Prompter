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
    let endpoint: URL
    let model: String

    var isOfficialOpenAI: Bool {
        endpoint.host?.lowercased() == "api.openai.com" && (endpoint.port ?? 443) == 443
            && endpoint.path == "/v1/chat/completions"
    }

    init(address: String, model: String) throws {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.fragment == nil, parts.query == nil, var url = parts.url else {
            throw PromptError("请填写 HTTPS API 地址，例如 https://api.openai.com/v1。")
        }
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw PromptError("请填写支持图片输入的模型名称。") }
        if url.path.isEmpty || url.path == "/" { url.appendPathComponent("v1") }
        if url.pathComponents.suffix(2) != ["chat", "completions"] {
            url.appendPathComponent("chat/completions")
        } else if url.hasDirectoryPath {
            url = url.deletingLastPathComponent().appendingPathComponent("completions", isDirectory: false)
        }
        self.endpoint = url
        self.model = model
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
    private var shortcuts: ShortcutPreferences?
    var keyBindings: ShortcutPreferences {
        get { shortcuts ?? ShortcutPreferences() }
        set { shortcuts = newValue }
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
        let provider = try Provider(address: address, model: model)
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard key.rangeOfCharacter(from: invalid) == nil else {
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
