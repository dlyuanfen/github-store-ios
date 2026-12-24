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

plugins, ipas = [], []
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

now = datetime.now(timezone(timedelta(hours=8))).isoformat(timespec="seconds")
out = {"name": "牛哥的插件源", "updatedAt": now, "plugins": plugins, "ipas": ipas}
path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent / "index.json"
path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n")
print(f"{path}: {len(plugins)} plugins, {len(ipas)} ipas")
