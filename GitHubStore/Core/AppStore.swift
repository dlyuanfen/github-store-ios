import Foundation
import BackgroundTasks

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    let api = GitHubAPI()
    let downloader = Downloader()

    // 登录态
    @Published private(set) var currentUser: GitHubUser?
    @Published private(set) var isLoggingIn = false
    @Published private(set) var pendingDeviceCode: DeviceCode?
    @Published var loginError: String?

    // 关注（星标 + 关注合并）
    @Published private(set) var following: [Repository] = []
    @Published private(set) var isRefreshingFollowing = false
    @Published var followingError: String?
    /// fullName -> 最新 release 缓存
    @Published private(set) var latestCache: [String: CachedRelease] = [:]
    /// fullName -> 用户已看过的 tag（红点判断）
    @Published private(set) var seenTags: [String: String] = [:]
    @Published private(set) var mutedRepos: Set<String> = []
    /// fullName -> 已发过通知的 tag。单独记账，避免详情/发现页刷新缓存后
    /// 把新版「吞掉」导致再也不弹窗（此前收不到通知的原因之一）。
    @Published private(set) var notifiedTags: [String: String] = [:]

    // 设置
    @Published var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Keys.notificationsEnabled) }
    }
    @Published private(set) var lastCheckedAt: Date?

    // 下载
    @Published private(set) var downloads: [DownloadedFile] = []

    // 订阅源
    @Published private(set) var sourceSections: [SourceSection] =
        Config.pluginSources.map { SourceSection(name: $0.name) }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let seenTags = "seenTags"
        static let notifiedTags = "notifiedTags"
        static let mutedRepos = "mutedRepos"
        static let latestCache = "latestCache"
        static let following = "followingCache"
        static let notificationsEnabled = "notificationsEnabled"
        static let lastCheckedAt = "lastCheckedAt"
        static let downloads = "downloads"
    }

    var isLoggedIn: Bool { currentUser != nil || api.token != nil }

    /// 有新版未看的仓库数（关注页角标）
    var unseenUpdateCount: Int {
        following.filter { hasUnseenUpdate($0) }.count
    }

    private init() {
        notificationsEnabled = defaults.object(forKey: Keys.notificationsEnabled) as? Bool ?? true
        seenTags = Self.load([String: String].self, key: Keys.seenTags, defaults: defaults) ?? [:]
        notifiedTags = Self.load([String: String].self, key: Keys.notifiedTags, defaults: defaults) ?? [:]
        mutedRepos = Set(defaults.stringArray(forKey: Keys.mutedRepos) ?? [])
        latestCache = Self.load([String: CachedRelease].self, key: Keys.latestCache, defaults: defaults) ?? [:]
        following = Self.load([Repository].self, key: Keys.following, defaults: defaults) ?? []
        downloads = Self.load([DownloadedFile].self, key: Keys.downloads, defaults: defaults) ?? []
        if let stamp = defaults.object(forKey: Keys.lastCheckedAt) as? Date {
            lastCheckedAt = stamp
        }
        if let token = Keychain.load() {
            api.token = token
            downloader.token = token
        }
        pruneMissingDownloads()
    }

    // MARK: - 持久化小工具

    private static func load<T: Decodable>(_ type: T.Type, key: String,
                                           defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    // MARK: - 登录 / 登出

    /// 启动时恢复登录态并检查一次更新。
    func bootstrap() async {
        Notifications.configure()
        if notificationsEnabled {
            // 已登录的老用户此前从没被申请过通知权限，这里补上
            _ = await Notifications.requestAuthorization()
        }
        if api.token != nil {
            await loadCurrentUser()
            await refreshFollowing(checkForUpdates: true)
        }
    }

    private func loadCurrentUser() async {
        do {
            currentUser = try await api.currentUser()
        } catch GitHubError.unauthorized {
            logout()
        } catch {
            // 网络问题不登出，保留 token 下次再试
        }
    }

    /// 设备码登录：先拿 user_code 给 UI 显示，再轮询授权结果。
    func startLogin() async {
        guard !isLoggingIn else { return }
        isLoggingIn = true
        loginError = nil
        defer {
            isLoggingIn = false
            pendingDeviceCode = nil
        }
        do {
            let code = try await api.requestDeviceCode()
            pendingDeviceCode = code
            let token = try await api.pollForToken(deviceCode: code)
            Keychain.save(token: token)
            api.token = token
            downloader.token = token
            await loadCurrentUser()
            _ = await Notifications.requestAuthorization()
            await refreshFollowing(checkForUpdates: false)
        } catch {
            loginError = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    func logout() {
        Keychain.delete()
        api.token = nil
        downloader.token = nil
        currentUser = nil
        following = []
        save(following, key: Keys.following)
    }

    // MARK: - 关注列表与更新检查

    func hasUnseenUpdate(_ repo: Repository) -> Bool {
        guard let latest = latestCache[repo.fullName],
              let seen = seenTags[repo.fullName] else { return false }
        return latest.tag != seen
    }

    func isMuted(_ repo: Repository) -> Bool {
        mutedRepos.contains(repo.fullName)
    }

    func toggleMute(_ repo: Repository) {
        if mutedRepos.contains(repo.fullName) {
            mutedRepos.remove(repo.fullName)
        } else {
            mutedRepos.insert(repo.fullName)
        }
        defaults.set(Array(mutedRepos), forKey: Keys.mutedRepos)
    }

    /// 记录某仓库最新 release（发现页/详情页顺带更新缓存）。
    func cacheLatest(_ release: Release, for fullName: String) {
        latestCache[fullName] = CachedRelease(tag: release.tagName,
                                              publishedAt: release.publishedAt)
        if seenTags[fullName] == nil {
            seenTags[fullName] = release.tagName
            notifiedTags[fullName] = release.tagName
            save(seenTags, key: Keys.seenTags)
            save(notifiedTags, key: Keys.notifiedTags)
        }
        save(latestCache, key: Keys.latestCache)
    }

    /// 打开详情时标记已看，消掉红点。
    func markSeen(_ repo: Repository) {
        guard let latest = latestCache[repo.fullName] else { return }
        seenTags[repo.fullName] = latest.tag
        notifiedTags[repo.fullName] = latest.tag
        save(seenTags, key: Keys.seenTags)
        save(notifiedTags, key: Keys.notifiedTags)
    }

    /// 拉星标+关注合并去重，并刷新每个仓库的最新 release。
    /// checkForUpdates 为 true 时，对新出现的版本发本地通知。
    func refreshFollowing(checkForUpdates: Bool) async {
        guard api.token != nil, !isRefreshingFollowing else { return }
        isRefreshingFollowing = true
        defer { isRefreshingFollowing = false }
        do {
            async let starred = api.starredRepositories()
            async let watched = api.watchedRepositories()
            let (starredList, watchedList) = try await (starred, watched)
            var merged: [String: Repository] = [:]
            for repo in starredList + watchedList {
                merged[repo.fullName] = repo
            }
            following = Array(merged.values)
            save(following, key: Keys.following)
            followingError = nil
        } catch GitHubError.unauthorized {
            logout()
            followingError = GitHubError.unauthorized.errorDescription
            return
        } catch {
            followingError = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            // 拉列表失败也继续用缓存列表查更新
            if following.isEmpty { return }
        }
        await refreshLatestReleases(notify: checkForUpdates)
        lastCheckedAt = Date()
        defaults.set(lastCheckedAt, forKey: Keys.lastCheckedAt)
        sortFollowing()
    }

    private func sortFollowing() {
        following.sort { lhs, rhs in
            let l = DateParsing.parse(latestCache[lhs.fullName]?.publishedAt)
            let r = DateParsing.parse(latestCache[rhs.fullName]?.publishedAt)
            switch (l, r) {
            case let (l?, r?): return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.fullName < rhs.fullName
            }
        }
    }

    /// 并发刷新最新 release（每批 8 个，控制限额消耗）。
    private func refreshLatestReleases(notify: Bool) async {
        let repos = following
        var index = 0
        while index < repos.count {
            let batch = Array(repos[index..<min(index + 8, repos.count)])
            index += batch.count
            await withTaskGroup(of: (String, Release?).self) { group in
                for repo in batch {
                    group.addTask { [api] in
                        let release = try? await api.latestRelease(fullName: repo.fullName)
                        return (repo.fullName, release ?? nil)
                    }
                }
                for await (fullName, release) in group {
                    guard let release else { continue }
                    let cached = CachedRelease(tag: release.tagName,
                                               publishedAt: release.publishedAt)
                    let previousSeen = seenTags[fullName]
                    latestCache[fullName] = cached
                    if previousSeen == nil {
                        // 第一次见到这个仓库：直接标记已看，不提醒历史版本
                        seenTags[fullName] = release.tagName
                        notifiedTags[fullName] = release.tagName
                    } else if notify, notificationsEnabled,
                              notifiedTags[fullName] != release.tagName,
                              previousSeen != release.tagName,
                              !mutedRepos.contains(fullName) {
                        Notifications.notifyNewRelease(repoFullName: fullName,
                                                       tag: release.tagName)
                        notifiedTags[fullName] = release.tagName
                    }
                }
            }
        }
        save(latestCache, key: Keys.latestCache)
        save(seenTags, key: Keys.seenTags)
        save(notifiedTags, key: Keys.notifiedTags)
    }

    /// 距上次检查超过间隔才自动查，避免切前台频繁打接口。
    func autoCheckIfNeeded(interval: TimeInterval = 15 * 60) async {
        guard api.token != nil else { return }
        if let last = lastCheckedAt, Date().timeIntervalSince(last) < interval {
            return
        }
        await refreshFollowing(checkForUpdates: true)
    }

    /// 后台刷新入口：查一遍关注仓库，有新版通知。
    func backgroundCheck() async {
        guard api.token != nil else { return }
        await refreshFollowing(checkForUpdates: true)
    }

    // MARK: - 下载记录

    func downloadedFile(for asset: ReleaseAsset) -> DownloadedFile? {
        downloads.first { $0.fileName == asset.name }
    }

    func fileURL(for download: DownloadedFile) -> URL {
        Downloader.downloadsDirectory.appendingPathComponent(download.fileName)
    }

    /// 下载资产到 Downloads 目录并登记。返回本地文件 URL。
    func download(asset: ReleaseAsset, repo: Repository, tag: String) async throws -> URL {
        let staging = try await downloader.download(asset: asset)
        let destination = Downloader.downloadsDirectory
            .appendingPathComponent(asset.name)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: staging, to: destination)
        let record = DownloadedFile(fileName: asset.name,
                                    repoFullName: repo.fullName,
                                    tag: tag,
                                    size: asset.size,
                                    downloadedAt: Date())
        downloads.removeAll { $0.fileName == asset.name }
        downloads.insert(record, at: 0)
        save(downloads, key: Keys.downloads)
        return destination
    }

    /// 拉取全部订阅源索引，单个失败保留旧列表并记错误，不影响其他源。
    func refreshPluginSource() async {
        for (index, source) in Config.pluginSources.enumerated() {
            guard let url = URL(string: source.url) else { continue }
            do {
                var req = URLRequest(url: url)
                req.cachePolicy = .reloadIgnoringLocalCacheData
                req.setValue("GitHubStore-iOS/\(Config.appVersion)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: req)
                if let http = response as? HTTPURLResponse,
                   !(200...299).contains(http.statusCode) {
                    throw GitHubError.http(http.statusCode, "订阅源加载失败")
                }
                let decoded = try JSONDecoder().decode(PluginSourceIndex.self, from: data)
                sourceSections[index].plugins = decoded.plugins
                sourceSections[index].ipas = decoded.ipas ?? []
                sourceSections[index].error = nil
            } catch {
                sourceSections[index].error = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
            }
        }
    }

    /// 下载插件源里的插件，登记到下载列表（来源记插件源名，版本记插件版本）。
    func download(sourcePlugin plugin: SourcePlugin, sourceName: String) async throws -> URL {
        let asset = plugin.asset
        let staging = try await downloader.download(asset: asset)
        let destination = Downloader.downloadsDirectory
            .appendingPathComponent(asset.name)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: staging, to: destination)
        let record = DownloadedFile(fileName: asset.name,
                                    repoFullName: sourceName,
                                    tag: plugin.version,
                                    size: asset.size,
                                    downloadedAt: Date())
        downloads.removeAll { $0.fileName == asset.name }
        downloads.insert(record, at: 0)
        save(downloads, key: Keys.downloads)
        return destination
    }

    func deleteDownload(_ download: DownloadedFile) {
        try? FileManager.default.removeItem(at: fileURL(for: download))
        downloads.removeAll { $0.fileName == download.fileName }
        save(downloads, key: Keys.downloads)
    }

    private func pruneMissingDownloads() {
        downloads = downloads.filter {
            FileManager.default.fileExists(atPath: fileURL(for: $0).path)
        }
    }
}

/// 后台刷新调度（系统决定实际执行时间，通常几小时一次）。
enum BackgroundRefresh {
    static func register() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Config.backgroundRefreshTaskID,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            schedule()
            let work = Task {
                await AppStore.shared.backgroundCheck()
                refreshTask.setTaskCompleted(success: true)
            }
            refreshTask.expirationHandler = {
                work.cancel()
                refreshTask.setTaskCompleted(success: false)
            }
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: Config.backgroundRefreshTaskID)
        // 最早 15 分钟后；系统会按使用习惯决定真正时间
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
