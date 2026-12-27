import Foundation

enum GitHubError: LocalizedError {
    case http(Int, String)
    case rateLimited(loggedIn: Bool)
    case unauthorized
    case network(String)
    case decoding(String)
    case deviceFlow(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let message):
            return "GitHub 返回 \(code)：\(message)"
        case .rateLimited(let loggedIn):
            return loggedIn
                ? "GitHub 接口限流了，等一会儿再刷新。"
                : "未登录时 GitHub 限流很严（每小时 60 次），登录后会好很多。"
        case .unauthorized:
            return "登录已失效，请重新登录。"
        case .network(let message):
            return "网络出错：\(message)"
        case .decoding:
            return "数据解析失败，稍后再试。"
        case .deviceFlow(let message):
            return message
        }
    }
}

struct DeviceCode: Decodable {
    let deviceCode: String
    let userCode: String
    let verificationURI: String
    let expiresIn: Int
    let interval: Int

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationURI = "verification_uri"
        case expiresIn = "expires_in"
        case interval
    }
}

private struct TokenResponse: Decodable {
    let accessToken: String?
    let error: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case error
        case errorDescription = "error_description"
    }
}

private struct SearchResponse: Decodable {
    let items: [Repository]
}

/// GitHub REST API 客户端。token 为 nil 时走未登录限额。
final class GitHubAPI {
    var token: String?

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    private func request(_ url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("GitHubStore-iOS/\(Config.appVersion)", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request(url))
        } catch {
            throw GitHubError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.network("无响应")
        }
        switch http.statusCode {
        case 200...299:
            break
        case 401:
            throw GitHubError.unauthorized
        case 403, 429:
            let remaining = http.value(forHTTPHeaderField: "X-RateLimit-Remaining")
            if remaining == "0" || http.statusCode == 429 {
                throw GitHubError.rateLimited(loggedIn: token != nil)
            }
            throw GitHubError.http(http.statusCode, Self.message(from: data))
        case 404:
            throw GitHubError.http(404, "没找到（仓库不存在或没有 release）")
        default:
            throw GitHubError.http(http.statusCode, Self.message(from: data))
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw GitHubError.decoding(String(describing: error))
        }
    }

    private static func message(from data: Data) -> String {
        struct Body: Decodable { let message: String? }
        if let body = try? JSONDecoder().decode(Body.self, from: data),
           let message = body.message {
            return message
        }
        return "请求失败"
    }

    private func apiURL(_ path: String, query: [URLQueryItem] = []) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        components.path = path
        if !query.isEmpty { components.queryItems = query }
        return components.url!
    }

    // MARK: - 仓库与 Release

    func searchRepositories(query: String) async throws -> [Repository] {
        let url = apiURL("/search/repositories", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "per_page", value: "30"),
        ])
        let result: SearchResponse = try await get(url)
        return result.items
    }

    func repository(fullName: String) async throws -> Repository {
        try await get(apiURL("/repos/\(fullName)"))
    }

    func releases(fullName: String, perPage: Int = 20) async throws -> [Release] {
        let url = apiURL("/repos/\(fullName)/releases", query: [
            URLQueryItem(name: "per_page", value: "\(perPage)"),
        ])
        let all: [Release] = try await get(url)
        return all.filter { !$0.draft }
    }

    /// 最新一条 release（包含预发布）；没有 release 时返回 nil。
    func latestRelease(fullName: String) async throws -> Release? {
        do {
            let list = try await releases(fullName: fullName, perPage: 5)
            return list.first
        } catch GitHubError.http(404, _) {
            return nil
        }
    }

    // MARK: - 登录用户

    func currentUser() async throws -> GitHubUser {
        try await get(apiURL("/user"))
    }

    func starredRepositories() async throws -> [Repository] {
        try await paginated("/user/starred")
    }

    func watchedRepositories() async throws -> [Repository] {
        try await paginated("/user/subscriptions")
    }

    private func paginated(_ path: String) async throws -> [Repository] {
        var result: [Repository] = []
        // 最多拉 5 页共 500 个，避免极端账号把限额耗光
        for page in 1...5 {
            let url = apiURL(path, query: [
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: "\(page)"),
            ])
            let batch: [Repository] = try await get(url)
            result.append(contentsOf: batch)
            if batch.count < 100 { break }
        }
        return result
    }

    // MARK: - OAuth 设备码流程

    func requestDeviceCode() async throws -> DeviceCode {
        var req = URLRequest(url: URL(string: "https://github.com/login/device/code")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = "client_id=\(Config.oauthClientID)&scope=\(Config.oauthScope)"
        req.httpBody = Data(body.utf8)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw GitHubError.deviceFlow("获取设备码失败，检查网络后重试。")
        }
        do {
            return try JSONDecoder().decode(DeviceCode.self, from: data)
        } catch {
            throw GitHubError.deviceFlow("获取设备码失败（Client ID 可能还没填）。")
        }
    }

    /// 轮询等待用户在浏览器授权。成功返回 token。
    func pollForToken(deviceCode: DeviceCode) async throws -> String {
        var interval = max(deviceCode.interval, 5)
        let deadline = Date().addingTimeInterval(TimeInterval(deviceCode.expiresIn))
        while Date() < deadline {
            try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
            var req = URLRequest(url: URL(string: "https://github.com/login/oauth/access_token")!)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let body = "client_id=\(Config.oauthClientID)"
                + "&device_code=\(deviceCode.deviceCode)"
                + "&grant_type=urn:ietf:params:oauth:grant-type:device_code"
            req.httpBody = Data(body.utf8)
            req.timeoutInterval = 30
            let data: Data
            do {
                (data, _) = try await session.data(for: req)
            } catch {
                // 切浏览器授权/Loon 节点切换会断连接，轮询期内重试而非直接失败
                if Date() < deadline { continue }
                throw GitHubError.deviceFlow("网络中断，请重新登录。")
            }
            let tokenResponse = try JSONDecoder().decode(TokenResponse.self, from: data)
            if let accessToken = tokenResponse.accessToken {
                return accessToken
            }
            switch tokenResponse.error {
            case "authorization_pending":
                continue
            case "slow_down":
                interval += 5
            case "expired_token":
                throw GitHubError.deviceFlow("设备码已过期，请重新登录。")
            case "access_denied":
                throw GitHubError.deviceFlow("你取消了授权。")
            default:
                throw GitHubError.deviceFlow(
                    tokenResponse.errorDescription ?? "授权失败，请重试。")
            }
        }
        throw GitHubError.deviceFlow("设备码已过期，请重新登录。")
    }
}
