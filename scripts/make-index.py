#!/usr/bin/env python3
"""生成订阅源 index.json：汇总 dlyuanfen 各仓库最新 Release 的插件与 IPA。
用法: python3 scripts/make-index.py [输出路径，默认仓库根 index.json]
发新版后跑一次并推送 index.json，订阅方下拉刷新即跟上。"""
import json, sys, urllib.request
from datetime import datetime, timezone, timedelta
from pathlib import Path

# repo, 显示名, 插件 id/entryClass（无插件填 None）, IPA bundle id（无 IPA 填 None）
REPOS = [
    ("imusic", "imusic", ("antunes", "AntunesPluginEntry"), "com.antunes.app"),
    ("yuedu", "阅读", ("banye", "BanyePluginEntry"), "com.dlyuanfen.yuedu"),
    ("hongguo", "红果", ("hongguo", "HongguoPluginEntry"), None),
    ("github-store-ios", "GitHub 商店", None, "com.dlyuanfen.githubstore"),
]

def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "dlyuanfen-index"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)

def entry(asset, version, updated, changelog):
    return {
        "filename": asset["name"],
        "version": version,
        "fileSize": asset["size"],
        "sha256": (asset.get("digest") or "").removeprefix("sha256:") or None,
        "downloadURL": asset["browser_download_url"],
        "updatedAt": updated,
        "changelog": changelog,
    }

SOURCE_URL = "https://raw.githubusercontent.com/dlyuanfen/github-store-ios/main/index.json"
# AltStore/SideStore app 元数据：repo -> subtitle, 描述, iconURL, tintColor, category, minOS, build, 实际IPA版本(与tag不同时), privacy
APP_META = {
    "imusic": ("音乐播放器", "imusic：基于 Antunes 的音乐播放器 IPA，与 Gnoix 插件同步发布。",
        "https://raw.githubusercontent.com/dlyuanfen/imusic/main/ipa/AppIcon.appiconset/AppIcon.png",
        "FF2D55", "music", "16.0", "1", "1.14.0",
        {"NSPhotoLibraryAddUsageDescription": "用于把分享的评论卡片保存到相册。"}),
    "yuedu": ("小说阅读器", "阅读：小说阅读器 IPA，与 Gnoix 插件同步发布，支持书源、本地导入与听书。",
        "https://raw.githubusercontent.com/dlyuanfen/yuedu/main/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png",
        "0A84FF", "books", "17.0", "2", None, {}),
    "github-store-ios": ("GitHub 仓库商店", "浏览/搜索 GitHub 仓库，下载 IPA 与 Gnoix 插件，关注仓库有新版时提醒。",
        "https://raw.githubusercontent.com/dlyuanfen/github-store-ios/main/GitHubStore/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
        "24292F", "utilities", "16.0", "1", "1.0", {}),
}

plugins, ipas, apps = [], [], []
for repo, name, plugin, bundle in REPOS:
    rel = get(f"https://api.github.com/repos/dlyuanfen/{repo}/releases/latest")
    version = rel["tag_name"].lstrip("v")
    updated = rel["published_at"]
    body = (rel.get("body") or "").strip().splitlines()
    changelog = body[0] if body else ""
    upd = {}
    if plugin:
        try:
            upd = get(f"https://raw.githubusercontent.com/dlyuanfen/{repo}/main/update.json")
        except Exception:
            pass
    for a in rel.get("assets", []):
        if a["name"].endswith(".gnoixplugin") and plugin:
            e = {"id": plugin[0], "name": name, **entry(a, version, updated, upd.get("changelog") or changelog),
                 "apiVersion": 1, "entryClass": plugin[1]}
            # 字段顺序对齐 Alxa 源
            plugins.append({k: e[k] for k in
                ("id","name","filename","version","apiVersion","entryClass","fileSize","sha256","downloadURL","updatedAt","changelog")})
        elif a["name"].endswith(".ipa") and bundle:
            e = {"id": bundle, "name": name, **entry(a, version, updated, changelog)}
            ipas.append({k: e[k] for k in
                ("id","name","filename","version","fileSize","sha256","downloadURL","updatedAt","changelog")})
            subtitle, desc, icon, tint, category, min_os, build, actual, privacy = APP_META[repo]
            ver = actual or version
            apps.append({
                "name": name, "bundleIdentifier": bundle, "developerName": "牛哥 (dlyuanfen)",
                "subtitle": subtitle, "localizedDescription": desc, "iconURL": icon,
                "tintColor": tint, "category": category,
                "version": ver, "versionDate": updated, "versionDescription": changelog,
                "downloadURL": a["browser_download_url"], "size": a["size"],
                "sha256": e["sha256"],
                "versions": [{"version": ver, "buildVersion": build, "date": updated,
                              "localizedDescription": changelog,
                              "downloadURL": a["browser_download_url"], "size": a["size"],
                              "sha256": e["sha256"], "minOSVersion": min_os}],
                "appPermissions": {"entitlements": [], "privacy": privacy},
            })

now = datetime.now(timezone(timedelta(hours=8))).isoformat(timespec="seconds")
out = {"name": "牛哥的插件源", "identifier": "com.dlyuanfen.source",
       "subtitle": "imusic / 阅读 / 红果 / GitHub 商店",
       "description": "牛哥的插件与 IPA 订阅源：Gnoix 插件看 plugins，AltStore/SideStore 看 apps，同一链接通用。",
       "iconURL": APP_META["github-store-ios"][2], "tintColor": "0A84FF",
       "sourceURL": SOURCE_URL, "updatedAt": now,
       "apps": apps, "news": [], "plugins": plugins, "ipas": ipas}
path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent / "index.json"
path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n")
print(f"{path}: {len(plugins)} plugins, {len(ipas)} ipas, {len(apps)} altstore apps")
