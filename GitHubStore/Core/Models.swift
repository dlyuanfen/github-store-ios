import Foundation

struct Repository: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let fullName: String
    let ownerLogin: String
    let ownerAvatarURL: String?
    let repoDescription: String?
    let stargazersCount: Int
    let language: String?
    let htmlURL: String
    let pushedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, language
        case fullName = "full_name"
        case owner
        case repoDescription = "description"
        case stargazersCount = "stargazers_count"
        case htmlURL = "html_url"
        case pushedAt = "pushed_at"
    }

    private struct Owner: Codable, Hashable {
        let login: String
        let avatarURL: String?
        enum CodingKeys: String, CodingKey {
            case login
            case avatarURL = "avatar_url"
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        fullName = try c.decode(String.self, forKey: .fullName)
        let owner = try c.decode(Owner.self, forKey: .owner)
        ownerLogin = owner.login
        ownerAvatarURL = owner.avatarURL
        repoDescription = try c.decodeIfPresent(String.self, forKey: .repoDescription)
        stargazersCount = (try? c.decode(Int.self, forKey: .stargazersCount)) ?? 0
        language = try c.decodeIfPresent(String.self, forKey: .language)
        htmlURL = (try? c.decode(String.self, forKey: .htmlURL))
            ?? "https://github.com/\(fullName)"
        pushedAt = try c.decodeIfPresent(String.self, forKey: .pushedAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(fullName, forKey: .fullName)
        try c.encode(Owner(login: ownerLogin, avatarURL: ownerAvatarURL), forKey: .owner)
        try c.encodeIfPresent(repoDescription, forKey: .repoDescription)
        try c.encode(stargazersCount, forKey: .stargazersCount)
        try c.encodeIfPresent(language, forKey: .language)
        try c.encode(htmlURL, forKey: .htmlURL)
        try c.encodeIfPresent(pushedAt, forKey: .pushedAt)
    }

    init(id: Int, name: String, fullName: String, ownerLogin: String,
         ownerAvatarURL: String?, repoDescription: String?,
         stargazersCount: Int, language: String?, htmlURL: String, pushedAt: String?) {
        self.id = id
        self.name = name
        self.fullName = fullName
        self.ownerLogin = ownerLogin
        self.ownerAvatarURL = ownerAvatarURL
        self.repoDescription = repoDescription
        self.stargazersCount = stargazersCount
        self.language = language
        self.htmlURL = htmlURL
        self.pushedAt = pushedAt
    }

    var avatarURL: URL? {
        guard let s = ownerAvatarURL else { return nil }
        return URL(string: s)
    }
}

struct Release: Codable, Identifiable, Hashable {
    let id: Int
    let tagName: String
    let name: String?
    let body: String?
    let publishedAt: String?
    let prerelease: Bool
    let draft: Bool
    let htmlURL: String
    let assets: [ReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case id, name, body, prerelease, draft, assets
        case tagName = "tag_name"
        case publishedAt = "published_at"
        case htmlURL = "html_url"
    }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        return tagName
    }

    var publishedDate: Date? { DateParsing.parse(publishedAt) }

    var installableAssets: [ReleaseAsset] {
        assets.filter { $0.isInstallable }
    }
}

struct ReleaseAsset: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let size: Int64
    let downloadCount: Int
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case id, name, size
        case downloadCount = "download_count"
        case browserDownloadURL = "browser_download_url"
    }

    var isInstallable: Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".ipa") || lower.hasSuffix(".tipa")
            || lower.hasSuffix(".gnoixplugin")
    }

    var kindLabel: String {
        let lower = name.lowercased()
        if lower.hasSuffix(".gnoixplugin") { return "插件" }
        if lower.hasSuffix(".tipa") { return "TIPA" }
        if lower.hasSuffix(".ipa") { return "IPA" }
        return "文件"
    }

    var downloadURL: URL? { URL(string: browserDownloadURL) }
}

struct GitHubUser: Codable, Hashable {
    let login: String
    let avatarURL: String?
    let name: String?

    enum CodingKeys: String, CodingKey {
        case login, name
        case avatarURL = "avatar_url"
    }
}

/// 缓存的最新 release 信息（用于关注页排序与红点判断）
struct CachedRelease: Codable, Hashable {
    var tag: String
    var publishedAt: String?
}

struct DownloadedFile: Codable, Identifiable, Hashable {
    var id: String { fileName }
    let fileName: String
    let repoFullName: String
    let tag: String
    let size: Int64
    let downloadedAt: Date
}

enum DateParsing {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ string: String?) -> Date? {
        guard let string else { return nil }
        return iso.date(from: string)
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }

    static func day(_ date: Date?) -> String {
        guard let date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

enum Format {
    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static func stars(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000)
        }
        if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000)
        }
        return "\(count)"
    }
}

/// 插件源索引（index.json，如 Alxa 源）
struct PluginSourceIndex: Codable {
    let updatedAt: String?
    let plugins: [SourcePlugin]
    let ipas: [SourcePlugin]?
}

/// 一个订阅源的加载结果（发现页一个 Section）
struct SourceSection: Identifiable {
    var id: String { name }
    let name: String
    var plugins: [SourcePlugin] = []
    var ipas: [SourcePlugin] = []
    var error: String?
}

struct SourcePlugin: Codable, Identifiable, Hashable {
    var id: String { pluginID }
    let pluginID: String
    let name: String
    let filename: String
    let version: String
    let fileSize: Int64?
    let sha256: String?
    let downloadURL: String
    let updatedAt: String?
    let changelog: String?

    enum CodingKeys: String, CodingKey {
        case pluginID = "id"
        case name, filename, version, fileSize, sha256, downloadURL, updatedAt, changelog
    }

    /// 转成下载器认识的资产（id 用文件名哈希，保证进度互不串）
    var asset: ReleaseAsset {
        ReleaseAsset(id: -abs(filename.hashValue % 1_000_000) - 7,
                     name: filename,
                     size: fileSize ?? 0,
                     downloadCount: 0,
                     browserDownloadURL: downloadURL)
    }
}
