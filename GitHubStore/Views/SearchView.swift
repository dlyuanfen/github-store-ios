import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var results: [Repository] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var hasSearched = false

    var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    ProgressView("搜索中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    EmptyStateView(icon: "exclamationmark.triangle",
                                   title: "搜索失败",
                                   message: errorMessage)
                } else if results.isEmpty {
                    EmptyStateView(
                        icon: "magnifyingglass",
                        title: hasSearched ? "没有结果" : "搜索 GitHub 仓库",
                        message: hasSearched
                            ? "换个关键词试试，或直接搜 owner/仓库名。"
                            : "搜到仓库后点进去，就能下载它的 IPA / 插件资产。")
                } else {
                    List(results) { repo in
                        NavigationLink {
                            RepoDetailView(repo: repo)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                RepoRow(repo: repo)
                                if let desc = repo.repoDescription, !desc.isEmpty {
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                        .padding(.leading, 60)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "仓库名，如 SideStore")
            .onSubmit(of: .search) {
                Task { await search() }
            }
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }
        do {
            // 直接输入 owner/repo 时优先精确打开
            if trimmed.contains("/"), !trimmed.contains(" ") {
                if let repo = try? await store.api.repository(fullName: trimmed) {
                    results = [repo]
                    hasSearched = true
                    return
                }
            }
            results = try await store.api.searchRepositories(query: trimmed)
            hasSearched = true
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            results = []
        }
    }
}
