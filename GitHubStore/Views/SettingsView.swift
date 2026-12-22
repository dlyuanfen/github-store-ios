import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var copiedCode = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                notificationSection
                aboutSection
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var accountSection: some View {
        Section("GitHub 账号") {
            if let user = store.currentUser {
                HStack(spacing: 12) {
                    AsyncImage(url: user.avatarURL.flatMap(URL.init(string:))) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            Color(.secondarySystemFill)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                    VStack(alignment: .leading) {
                        Text(user.name ?? user.login).font(.body.weight(.semibold))
                        Text("@\(user.login)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Button("退出登录", role: .destructive) {
                    store.logout()
                }
            } else if let code = store.pendingDeviceCode {
                VStack(alignment: .leading, spacing: 10) {
                    Text("在浏览器打开 github.com/login/device，输入这个短码授权：")
                        .font(.subheadline)
                    HStack {
                        Text(code.userCode)
                            .font(.system(.title2, design: .monospaced).weight(.bold))
                            .textSelection(.enabled)
                        Spacer()
                        Button(copiedCode ? "已复制" : "复制") {
                            UIPasteboard.general.string = code.userCode
                            copiedCode = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    if let url = URL(string: code.verificationURI) {
                        Link("打开授权页面", destination: url)
                    }
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("等待授权中…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            } else {
                Button {
                    Task { await store.startLogin() }
                } label: {
                    HStack {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                        Text(store.isLoggingIn ? "正在获取设备码…" : "登录 GitHub")
                    }
                }
                .disabled(store.isLoggingIn)
                Text("设备码登录，不用输密码、不用建 Token。只读权限：拉你的星标和关注列表，不会改你的账号。Token 只存在这台手机的钥匙串里。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            if let error = store.loginError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundColor(.red)
            }
        }
    }

    private var notificationSection: some View {
        Section("更新提醒") {
            Toggle("新版通知", isOn: $store.notificationsEnabled)
                .onChange(of: store.notificationsEnabled) { enabled in
                    if enabled {
                        Task { _ = await Notifications.requestAuthorization() }
                    }
                }
            Text("App 会在后台定时检查你星标和关注的仓库（系统决定实际时间，通常几小时一次），发现新 release 就发通知。打开 App 时也会检查一次。单个仓库可在「关注」页左滑关提醒。")
                .font(.footnote)
                .foregroundColor(.secondary)
            if let last = store.lastCheckedAt {
                LabeledContent("上次检查", value: DateParsing.relative(last))
            }
        }
    }

    private var aboutSection: some View {
        Section("关于") {
            LabeledContent("版本", value: Config.appVersion)
            Text("浏览 GitHub 仓库的 release，下载 IPA / TIPA / Gnoix 插件，再分享给签名工具安装。iOS 不允许 App 直接安装 App，所以下载后需要用 SideStore、全能签或 Gnoix 打开。")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }
}
