import Foundation

enum Config {
    /// GitHub OAuth App 的 Client ID（设备码流程）。
    /// TODO: 填入在 dlyuanfen 账号下创建的 OAuth App Client ID 后即可登录。
    static let oauthClientID = "Ov23liteqFnWK9kZfn4O"

    /// 设备码流程 scope：空 scope 即可读取公开仓库的星标/关注列表，
    /// 不申请任何写权限。read:user 仅用于显示登录用户名头像，可选。
    static let oauthScope = "read:user"

    static let bundleID = "com.dlyuanfen.githubstore"
    static let backgroundRefreshTaskID = "com.dlyuanfen.githubstore.refresh"
    static let appVersion = "1.1.0"

    /// 内置订阅源：自己的源（插件 + IPA）在前，Alxa 源在后
    static let pluginSources: [(name: String, url: String)] = [
        ("牛哥的插件源", "https://raw.githubusercontent.com/dlyuanfen/github-store-ios/main/index.json"),
        ("Alxa 插件源", "https://raw.githubusercontent.com/iLuxb/Alxa-GnoixPlugin/main/index.json"),
    ]
}
