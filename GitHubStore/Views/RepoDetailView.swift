import SwiftUI
import Translation

struct RepoDetailView: View {
    @EnvironmentObject private var store: AppStore
    let repo: Repository

    @State private var releases: [Release] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showAllAssets = false
    @State private var expandedReleaseIDs: Set<Int> = []
    @State private var shareItem: DownloadsView.ShareItem?
    @State private var downloadError: String?

    var body: some View {
        List {
            headerSection
            if isLoading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("加载版本中…")
                        Spacer()
                    }
                }
            } else if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Button("重试") {
                        Task { await load() }
                    }
                }
            } else if releases.isEmpty {
                Section {
                    Text("这个仓库还没有发布 release。")
                        .foregroundColor(.secondary)
                }
            } else {
                ForEach(releases) { release in
                    releaseSection(release)
                }
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Toggle("全部资产", isOn: $showAllAssets)
                    .toggleStyle(.button)
                    .font(.caption)
            }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .alert("下载失败", isPresented: Binding(
            get: { downloadError != nil },
            set: { if !$0 { downloadError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(downloadError ?? "")
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 14) {
                RepoAvatar(repo: repo, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(repo.fullName)
                        .font(.headline)
                        .lineLimit(2)
                    HStack(spacing: 10) {
                        if repo.stargazersCount > 0 {
                            Label(Format.stars(repo.stargazersCount),
                                  systemImage: "star.fill")
                        }
                        if let language = repo.language {
                            Text(language)
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            }
            if let desc = repo.repoDescription, !desc.isEmpty {
                AutoTranslatedText(original: desc, font: .subheadline)
            }
            HStack(spacing: 12) {
                if let url = URL(string: repo.htmlURL) {
                    Link(destination: url) {
                        Label("在 GitHub 打开", systemImage: "safari")
                    }
                }
                Spacer()
                if store.following.contains(where: { $0.fullName == repo.fullName }) {
                    Button {
                        store.toggleMute(repo)
                    } label: {
                        Label(store.isMuted(repo) ? "开提醒" : "关提醒",
                              systemImage: store.isMuted(repo) ? "bell" : "bell.slash")
                    }
                }
            }
            .font(.subheadline)
        }
    }

    @ViewBuilder
    private func releaseSection(_ release: Release) -> some View {
        Section {
            if let body = release.body,
               !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if expandedReleaseIDs.contains(release.id) {
                        // 展开更新说明即自动翻译成中文，可切回原文
                        AutoTranslatedText(original: body, font: .footnote)
                            .foregroundColor(.secondary)
                    } else {
                        Text(body)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .lineLimit(4)
                    }
                    Button(expandedReleaseIDs.contains(release.id) ? "收起" : "展开更新说明") {
                        if expandedReleaseIDs.contains(release.id) {
                            expandedReleaseIDs.remove(release.id)
                        } else {
                            expandedReleaseIDs.insert(release.id)
                        }
                    }
                    .font(.footnote)
                }
            }
            let assets = showAllAssets ? release.assets : release.installableAssets
            if assets.isEmpty {
                Text(showAllAssets ? "这个版本没有附件。" : "这个版本没有 IPA / 插件资产，点右上角看全部资产。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(assets) { asset in
                    AssetRow(asset: asset) {
                        await download(asset, release: release)
                    } onShare: { url in
                        shareItem = DownloadsView.ShareItem(url: url)
                    }
                }
            }
        } header: {
            HStack(spacing: 8) {
                Text(release.displayName)
                if release.prerelease {
                    Text("预发布")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.2))
                        .foregroundColor(.orange)
                        .clipShape(Capsule())
                }
                Spacer()
                Text(DateParsing.day(release.publishedDate))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func load() async {
        isLoading = releases.isEmpty
        errorMessage = nil
        do {
            releases = try await store.api.releases(fullName: repo.fullName)
            if let latest = releases.first {
                store.cacheLatest(latest, for: repo.fullName)
            }
            store.markSeen(repo)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
        isLoading = false
    }

    private func download(_ asset: ReleaseAsset, release: Release) async {
        do {
            let url = try await store.download(asset: asset, repo: repo,
                                               tag: release.tagName)
            shareItem = DownloadsView.ShareItem(url: url)
        } catch {
            downloadError = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }
}

/// 资产行：文件名/大小 + 下载胶囊按钮（带进度）或分享按钮
private struct AssetRow: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var downloader: Downloader
    let asset: ReleaseAsset
    let onDownload: () async -> Void
    let onShare: (URL) -> Void

    init(asset: ReleaseAsset,
         onDownload: @escaping () async -> Void,
         onShare: @escaping (URL) -> Void) {
        self.asset = asset
        self.onDownload = onDownload
        self.onShare = onShare
        self.downloader = AppStore.shared.downloader
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Text("\(asset.kindLabel) · \(Format.bytes(asset.size))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let progress = downloader.progress[asset.id] {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                }
            }
            Spacer()
            if downloader.isDownloading(asset.id) {
                Text("\(Int((downloader.progress[asset.id] ?? 0) * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            } else if let existing = store.downloadedFile(for: asset) {
                Button("分享") {
                    onShare(store.fileURL(for: existing))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button("下载") {
                    Task { await onDownload() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .clipShape(Capsule())
            }
        }
        .padding(.vertical, 2)
    }
}

/// 介绍 / 更新说明自动翻译成中文：展开即自动翻，可切回原文。
/// iOS 17.4+ 用系统翻译（免 Key，首次可能提示下载语言包），旧系统走在线兜底。
struct AutoTranslatedText: View {
    let original: String
    var font: Font = .subheadline

    var body: some View {
        if Translator.isMostlyChinese(original) {
            Text(original).font(font)
        } else if #available(iOS 17.4, *) {
            SystemTranslatedText(original: original, font: font)
        } else {
            OnlineTranslatedText(original: original, font: font)
        }
    }
}

private struct TranslatedContent: View {
    let original: String
    let translated: String?
    let isTranslating: Bool
    let failed: Bool
    let font: Font
    let onRetry: () -> Void
    @State private var showOriginal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let translated, !showOriginal {
                Text(translated).font(font)
            } else {
                Text(original).font(font)
            }
            HStack(spacing: 12) {
                if isTranslating {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("正在翻译成中文…")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                } else if translated != nil {
                    Button(showOriginal ? "看中文翻译" : "看原文") {
                        showOriginal.toggle()
                    }
                    .font(.caption)
                } else if failed {
                    Text("翻译失败")
                        .font(.caption)
                        .foregroundColor(.orange)
                    Button("重试翻译") { onRetry() }
                        .font(.caption)
                }
            }
        }
    }
}

@available(iOS 17.4, *)
private struct SystemTranslatedText: View {
    let original: String
    let font: Font
    @State private var translated: String?
    @State private var isTranslating = false
    @State private var failed = false
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        TranslatedContent(original: original, translated: translated,
                          isTranslating: isTranslating, failed: failed,
                          font: font) {
            failed = false
            if configuration == nil {
                start()
            } else {
                configuration?.invalidate()
            }
        }
        .task(id: original) { start() }
        .translationTask(configuration) { session in
            guard configuration != nil, translated == nil else { return }
            isTranslating = true
            failed = false
            do {
                try await session.prepareTranslation()
                var parts: [String] = []
                for chunk in Translator.chunks(Translator.cleaned(original)) {
                    let response = try await session.translate(chunk)
                    parts.append(response.targetText)
                }
                translated = parts.joined(separator: "\n")
            } catch {
                // 系统翻译不可用时尝试在线兜底，仍失败才提示重试
                if let online = try? await Translator.translateOnline(original) {
                    translated = online
                } else {
                    failed = true
                }
            }
            isTranslating = false
        }
    }

    private func start() {
        guard translated == nil, configuration == nil else { return }
        configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: "en"),
            target: Locale.Language(identifier: "zh-Hans"))
    }
}

private struct OnlineTranslatedText: View {
    let original: String
    let font: Font
    @State private var translated: String?
    @State private var isTranslating = false
    @State private var failed = false

    var body: some View {
        TranslatedContent(original: original, translated: translated,
                          isTranslating: isTranslating, failed: failed,
                          font: font) {
            Task { await translate() }
        }
        .task(id: original) { await translate() }
    }

    private func translate() async {
        guard translated == nil, !isTranslating else { return }
        isTranslating = true
        failed = false
        do {
            translated = try await Translator.translateOnline(original)
        } catch {
            failed = true
        }
        isTranslating = false
    }
}
