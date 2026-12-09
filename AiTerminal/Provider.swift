#if os(macOS)
import Foundation
import Darwin

nonisolated struct PromptError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

nonisolated struct Provider {
    let endpoint: URL
    let model: String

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

    static var initial: Self {
        // Older versions already saved the address and model in defaults.
        Self(address: UserDefaults.standard.string(forKey: "provider.address") ?? "https://api.openai.com/v1",
             model: UserDefaults.standard.string(forKey: "provider.model") ?? "gpt-4o-mini", key: "")
    }

    static var fileURL: URL {
        URL.applicationSupportDirectory
            .appending(component: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName)
            .appending(component: "provider.json")
    }

    static func load(from file: URL = fileURL) throws -> Self {
        do {
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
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
        let settings = Self(address: address.trimmingCharacters(in: .whitespacesAndNewlines), model: provider.model, key: key)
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
