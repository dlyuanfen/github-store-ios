# GitHub 商店（iOS）

原生 SwiftUI 的 GitHub release 浏览器，专为在 iPhone 上下载 IPA / TIPA / Gnoix 插件而做。

## 牛哥的订阅源

把下面这个地址添加到 AltStore / SideStore / Gnoix 等商店的源里，即可订阅牛哥自己的插件、IPA 和收藏应用：

```
https://raw.githubusercontent.com/dlyuanfen/github-store-ios/main/index.json
```

## 截图

| 发现 | 关注 | 搜索 | 下载 |
| --- | --- | --- | --- |
| ![发现](screenshots/discover.jpg) | ![关注](screenshots/following.jpg) | ![搜索](screenshots/search.jpg) | ![下载](screenshots/downloads.jpg) |

## 功能

- **登录 GitHub（设备码）**：App 里点登录，浏览器打开 github.com/login/device 输入短码授权，不用密码、不用建 Token。只读权限，Token 只存本机钥匙串。
- **星标 + 关注更新提醒**：登录后自动拉取你星标（star）和关注（watch）的仓库，按最近发版排序；后台定时检查，有新 release 发本地通知，关注页红点 + 角标。单个仓库可左滑关提醒。
- **发现**：内置 imusic / 阅读 / 红果（插件 + IPA 同仓发布），按 IPA / 插件筛选。
- **插件源**：内置 Alxa 插件源（`iLuxb/Alxa-GnoixPlugin` 的 index.json），发现页直接列出源内插件，带版本/大小/更新说明，点下载后分享给 Gnoix 导入；源更新后下拉刷新即可。
- **搜索**：搜 GitHub 仓库（支持直接输入 `owner/repo`）。
- **详情**：release 列表、更新说明、资产默认只列 `.ipa` / `.tipa` / `.gnoixplugin`（可切换看全部），带进度下载。
- **下载管理**：下载完分享给 SideStore / 全能签 / Gnoix 安装（iOS 不允许 App 直接装 App）。

未登录也能用发现和搜索，只是 GitHub 接口限流较严（每小时 60 次）。

## 构建

GitHub Actions 自动打包未签名 IPA（`.github/workflows/build-ipa.yml`），下载 artifact 后用自己的签名工具安装。本地工程由 XcodeGen 生成：

```bash
brew install xcodegen
xcodegen generate
open GitHubStore.xcodeproj
```

- Bundle ID：`com.dlyuanfen.githubstore`
- 最低 iOS 16，无第三方依赖

## 登录配置

OAuth Client ID 在 `GitHubStore/Core/Config.swift` 的 `oauthClientID`。需要在 GitHub 账号下创建一个 OAuth App 并启用 Device Flow，填入 Client ID 后设备码登录才可用。
