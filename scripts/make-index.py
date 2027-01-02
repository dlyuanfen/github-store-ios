#!/usr/bin/env python3
"""生成订阅源 index.json：牛哥自己的插件/IPA + 收藏仓库的 IPA，同一链接双格式。
Gnoix/商店读 plugins/ipas，AltStore/SideStore 读 apps。
用法: python3 scripts/make-index.py [输出路径]
任一仓库发新版后跑一次并推送 index.json，订阅方下拉刷新即跟上。
不走 GitHub API（免限流）：latest 跳转 + expanded_assets 解析资产，
bundle id/版本从 IPA 内 Info.plist 远程 range 读取（不整包下载）。"""
import hashlib, html as html_lib, json, plistlib, re, struct, sys, urllib.parse, urllib.request, zlib
from datetime import datetime, timezone, timedelta
from email.utils import parsedate_to_datetime
from pathlib import Path

UA = {"User-Agent": "Mozilla/5.0 dlyuanfen-index"}
SOURCE_URL = "https://raw.githubusercontent.com/dlyuanfen/github-store-ios/main/index.json"

# 牛哥自己的：repo, 显示名, 插件(id, entryClass)或None, IPA bundle或None
OWN = [
    ("dlyuanfen/imusic", "imusic", ("antunes", "AntunesPluginEntry"), "com.dlyuanfen.imusic"),
    ("dlyuanfen/yuedu", "阅读", ("banye", "BanyePluginEntry"), "com.dlyuanfen.yuedu"),
    ("dlyuanfen/hongguo", "红果", ("hongguo", "HongguoPluginEntry"), "com.dlyuanfen.hongguo"),
    ("dlyuanfen/github-store-ios", "GitHub 商店", None, "com.dlyuanfen.githubstore"),
    ("dlyuanfen/aixuexi-ios", "爱学习", None, "com.dlyuanfen.aixuexi"),
]
# 置顶插件（牛哥指定 2026-12-28 放源最上面、同步更新）：每次刷新自动拉最新 Release
# repo, 显示名, 插件id, entryClass；plugins 列表第一位
TOP_PLUGIN = ("oilycn/Gnoix-ThreeAppBypassPlugin", "3 App 自动突破",
              "threeappbypass", "GnoixThreeAppBypassPlugin")
# 收藏仓库：repo, 显示名, 优先资产名(子串,None=第一个.ipa), 官方源json(有则直接合并其apps[0])
COLLECTED = [
    ("kolbicz/Cyanide-terminus", "Cyanide Terminus", None, None),
    ("34306/jinsb", "jinsb", "jinsb.ipa", None),
    ("dlyuanfen/freeside-cn", "Freeside 汉化版", "Freeside.ipa", None),
    ("Kianuni/Erosion-CN", "Erosion-CN", None, "https://raw.githubusercontent.com/Kianuni/Erosion-CN/main/apps.json"),
    ("Wow-CaiCai/Coda", "Coda", None, "https://github.com/Wow-CaiCai/Coda/releases/latest/download/altstore.json"),
    ("soci-art/3uFPSync-iOS", "3uFPSync", None, None),
    ("huami1314/Facet", "Facet", None, None),
    ("OOIUa/hongguo-ios", "红果独立版", None, "https://github.com/OOIUa/hongguo-ios/releases/latest/download/source.json"),
    ("Anyu1014/Antunes", "Antunes", None, None),
    ("huami1314/WCLab", "WCLab", None, None),
    ("huami1314/mloc", "MLoc", None, None),
    ("LiveContainer/LiveContainer", "LiveContainer", "LiveContainer.ipa", None),
    ("Re13orn/IPA-Decrypt", "IPA-Decrypt", None, None),
    ("hseons/WQManager", "WQManager", "WQManager-", None),
    ("FrizzleM/SideInstaller", "SideInstaller", None, None),
    ("oilycn/Gnoix", "Gnoix", None, None),
    ("Sami-Wali/ryP0", "ryP0", None, None),
    ("ResistanceTo/MiniWatts", "MiniWatts", None, "https://github.com/ResistanceTo/MiniWatts/releases/latest/download/apps.json"),
    ("mengangs/Cloudn", "Cloudn", None, "https://raw.githubusercontent.com/mengangs/Cloudn/main/altstore.json"),
    ("Kianuni/Camlo", "Camlo", None, "https://raw.githubusercontent.com/Kianuni/Camlo/main/apps.json"),
]
# 收藏但走 AltGallery 条目（图标/版本现成）：排在收藏区、AltGallery 全量之前
FAVORITES_ALT = ["Beans Music", "DouDuo", "GuoDuo", "i短剧", "KMusic", "Kumone"]
# 置顶（牛哥 2026-12-30 指定 Cyanide Terminus 最上，其后 Erosion-CN、MLoc、iPadn 原有顺序不变）：apps/ipas 都排最前
PINNED_BUNDLES = ["com.zeroxjf.ios-cyanide1", "com.dlyuanfen.aixuexi", "com.jbdotparty.Erosion", "com.huami.mloc", "app.local.iPadn"]
# 牛哥同意托管到自己 GitHub 的闭源/下架应用：包在 github-store-ios 的
# hosted-apps 预发布 Release（必须保持 pre-release，否则 latest 会顶掉商店 IPA）。
# 本地包在 hosted/ 目录（不入仓，浏览器上传 Release 资产）。
HOSTED = [
    {"name": "香色闺阁", "bundleIdentifier": "com.appbox.StandarReader",
     "developerName": "香色闺阁", "subtitle": "小说阅读器",
     "localizedDescription": "香色闺阁 2.56.1：小说阅读器，支持书源导入、本地书籍与听书。牛哥收藏托管，来自原作者包。",
     "iconURL": "https://github.com/dlyuanfen/github-store-ios/releases/download/hosted-apps/xiangse.png",
     "tintColor": "0A84FF", "category": "books", "version": "2.56.1",
     "buildVersion": "2.56.1", "minOSVersion": "10.0", "size": 2256340,
     "sha256": "fa8ae345442d1700724ebdf5c543fd62306eca366282fc0445db463f21ea7bcd",
     "downloadURL": "https://github.com/dlyuanfen/github-store-ios/releases/download/hosted-apps/xiangse.ipa",
     "privacy": {"NSPhotoLibraryAddUsageDescription": "需要您的同意,才能存储图片,是否允许我们使用相册权限?",
                 "NSPhotoLibraryUsageDescription": "需要您的同意,才能读取照片用于自定义阅读背景,是否允许读取照片?"}},
    {"name": "源阅读", "bundleIdentifier": "com.yuedu.sourceread",
     "developerName": "源阅读", "subtitle": "小说阅读器",
     "localizedDescription": "源阅读 1.5.0（已下架）：小说阅读器，支持书源导入、换源、本地书籍与听书。牛哥收藏托管。",
     "iconURL": "https://github.com/dlyuanfen/github-store-ios/releases/download/hosted-apps/yuanyuedu.png",
     "tintColor": "0A84FF", "category": "books", "version": "1.5.0",
     "buildVersion": "132", "minOSVersion": "11.0", "size": 30988826,
     "sha256": "a0943c90b26e3f75318e04e241effb03c1f1fd9023ac87bef6e9c3869138ab6a",
     "downloadURL": "https://github.com/dlyuanfen/github-store-ios/releases/download/hosted-apps/yuanyuedu.ipa",
     "privacy": {"NSCameraUsageDescription": "通过二维码导入源需要用到相机权限",
                 "NSLocalNetworkUsageDescription": "启用访问本地网络设备进行投屏",
                 "NSPhotoLibraryUsageDescription": "通过二维码图片导入源需要用到相册权限"}},
]
ALTGALLERY_URL = "https://raw.githubusercontent.com/bebound/AltGallery/master/all-apps.json"
APP_META = {  # 自己的 app: subtitle, 描述, icon, tint, category, minOS, build, 实际版本, privacy
    "dlyuanfen/imusic": ("音乐播放器", "imusic：聚合音乐播放器 IPA，网易云、QQ、酷狗、汽水、Apple Music 五平台，与 Gnoix 插件同步发布。",
        "https://raw.githubusercontent.com/dlyuanfen/imusic/main/ipa/AppIcon.appiconset/AppIcon.png",
        "FF2D55", "music", "16.0", "1", None,
        {"NSPhotoLibraryAddUsageDescription": "用于把分享的评论卡片保存到相册。"}),
    "dlyuanfen/yuedu": ("小说阅读器", "阅读：小说阅读器 IPA，与 Gnoix 插件同步发布，支持书源、本地导入与听书。",
        "https://raw.githubusercontent.com/dlyuanfen/yuedu/main/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png",
        "0A84FF", "books", "17.0", "2", None, {}),
    "dlyuanfen/hongguo": ("短剧播放器", "红果：短剧客户端 IPA，与 Gnoix 插件同步发布，无底栏小房子导航。",
        "https://raw.githubusercontent.com/OOIUa/hongguo-ios/main/distribution/icon.png",
        "FF3B30", "entertainment", "16.0", "16", None,
        {"NSLocalNetworkUsageDescription": "用于发现同一局域网内的 DLNA 电视，在你选择设备后投放当前剧集。",
         "NSPhotoLibraryAddUsageDescription": "用于把红果账号登录二维码保存到相册，便于在另一台设备上扫码。"}),
    "dlyuanfen/github-store-ios": ("GitHub 仓库商店", "浏览/搜索 GitHub 仓库，下载 IPA 与 Gnoix 插件，关注仓库有新版时提醒。",
        "https://raw.githubusercontent.com/dlyuanfen/github-store-ios/main/GitHubStore/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
        "24292F", "utilities", "16.0", "2", None, {}),
    "dlyuanfen/aixuexi-ios": ("拼音与数学学习", "爱学习：小朋友的学习 App。拼音课程地图 63 课、拼读小课堂、拼音测验、跟读闯关读对表扬、独立游戏乐园 20 个动态游戏（拖拽拼读、声调滑梯、过河搭桥、拼音消消乐、喂小熊猫、拼音大转盘、记忆翻牌、凑十搬苹果等）、陪学小熊猫撒花表扬、奖杯墙；数学 15 种一年级题型点选答题；内置标准普通话语音，点读发音标准清晰。",
        "https://raw.githubusercontent.com/dlyuanfen/aixuexi-ios/main/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
        "FF9500", "education", "17.0", "12", None,
        {"NSMicrophoneUsageDescription": "爱学习需要使用麦克风，听小朋友跟读拼音，读对了会表扬他。",
         "NSSpeechRecognitionUsageDescription": "爱学习需要语音识别，判断小朋友跟读得对不对，读对了会表扬他。"}),
}


def fetch(url, headers=None):
    req = urllib.request.Request(url, headers={**UA, **(headers or {})})
    return urllib.request.urlopen(req, timeout=60)

def get_json(url):
    last = None
    if "raw.githubusercontent.com" in url:  # 防 raw CDN 旧缓存刷出空 sha/旧 changelog
        url += ("&" if "?" in url else "?") + "t=" + str(int(datetime.now(timezone.utc).timestamp()))
    for _ in range(3):  # raw CDN 偶发失败/滞后时重试，避免插件 sha/changelog 丢失
        try:
            with fetch(url) as r:
                return json.load(r)
        except Exception as e:
            last = e
    raise last


# ---- 说明充实：仓库 description + README 首段作简介，Release notes 作更新说明 ----
# 商店端读 subtitle（短）/ localizedDescription（简介）/ versionDescription（最近更新说明），
# ipas 读 changelog。AltGallery 条目不走这里，原说明保留。
_meta_cache = {}

def _clean_md(text, limit):
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = re.sub(r"!\[[^\]]*\]\([^)]*\)", " ", text)          # 图片/徽章
    text = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", text)       # 链接留文字
    text = re.sub(r"<[^>]+>", " ", text)
    lines = []
    for ln in text.splitlines():
        ln = ln.strip().lstrip("#>*-+ ").strip()
        ln = re.sub(r"[*_`~|]", "", ln)
        ln = re.sub(r"\s+", " ", ln)
        if len(ln) < 4 or ln.lower().startswith(("http", "www.")):
            continue
        if re.fullmatch(r"[-=:\s]+", ln):
            continue
        lines.append(ln)
    out = "\n".join(lines)
    return out[:limit].rstrip()

def _readme_intro(repo):
    for fn in ("README.md", "readme.md", "README.MD"):
        try:
            with fetch(f"https://raw.githubusercontent.com/{repo}/HEAD/{fn}") as r:
                md = r.read().decode("utf-8", "ignore")
        except Exception:
            continue
        # 跳过标题/徽章，取前几个有实质内容的段落
        paras, cur = [], []
        for ln in md.splitlines():
            if ln.strip():
                cur.append(ln)
            elif cur:
                paras.append("\n".join(cur)); cur = []
        if cur:
            paras.append("\n".join(cur))
        picked = []
        for para in paras:
            cleaned = _clean_md(para, 500)
            if len(cleaned) < 12:
                continue
            if cleaned.lower() in (repo.split("/")[1].lower(),) or " " not in cleaned and len(cleaned) < 30:
                continue
            if "://" in cleaned and len(cleaned) < 60:
                continue
            picked.append(cleaned)
            if sum(len(x) for x in picked) > 500 or len(picked) >= 3:
                break
        if picked:
            return "\n".join(picked)[:800]
    return ""

def repo_meta(repo):
    """返回 (subtitle, 简介)。仓库 description + README 首段，抓不到返回空。"""
    if repo in _meta_cache:
        return _meta_cache[repo]
    desc = ""
    try:
        with fetch(f"https://github.com/{repo}") as r:
            page = r.read().decode("utf-8", "ignore")
        m = re.search(r'<meta name="description" content="([^"]*)"', page)
        if m:
            desc = html_lib.unescape(m.group(1)).strip()
            desc = re.sub(rf"\s*-\s*{re.escape(repo)}$", "", desc)
            desc = re.sub(r"\s*Contribute to .*? development by creating an account on GitHub\.$", "", desc)
    except Exception as e:
        print(f"  仓库说明抓取失败 {repo}: {e}", file=sys.stderr)
    intro = _readme_intro(repo)
    parts = []
    for part in (desc, intro):
        if part and part not in "\n".join(parts):
            parts.append(part)
    full = "\n".join(parts)[:1000]
    first = re.split(r"[。！？\n]", intro or desc)[0].strip()
    subtitle = first[:60] if len(first) >= 6 else desc[:60]
    _meta_cache[repo] = (subtitle, full)
    return _meta_cache[repo]

def release_notes(repo, tag):
    if not tag:
        return ""
    try:
        with fetch(f"https://github.com/{repo}/releases/tag/{urllib.parse.quote(tag, safe='')}") as r:
            page = r.read().decode("utf-8", "ignore")
    except Exception as e:
        print(f"  Release 说明抓取失败 {repo} {tag}: {e}", file=sys.stderr)
        return ""
    i = page.find("markdown-body")
    if i < 0:
        return ""
    seg = page[i:]
    seg = re.split(r">\s*Assets\b", seg)[0]
    seg = re.sub(r"</(p|li|h[1-6]|tr|div)>|<br\s*/?>", "\n", seg)
    seg = re.sub(r"<li[^>]*>", "- ", seg)
    seg = re.sub(r"<[^>]+>", " ", seg)
    seg = html_lib.unescape(seg)
    seg = seg.split(">", 1)[-1] if seg.startswith("markdown-body") else seg
    lines = [re.sub(r"[ \t]+", " ", ln).strip() for ln in seg.splitlines()]
    lines = [ln for ln in lines if ln and "Uh oh!" not in ln and "<" not in ln
             and "data-view-component" not in ln]
    return "\n".join(lines)[:2000].rstrip()

def _first_release_tag(repo):
    """全部是 pre-release 的仓库 /releases/latest 落回列表页，取列表里第一个 tag。"""
    with fetch(f"https://github.com/{repo}/releases") as r:
        page = r.read().decode("utf-8", "ignore")
    m = re.search(rf'href="/{re.escape(repo)}/releases/tag/([^"]+)"', page)
    if not m:
        raise RuntimeError(f"{repo} releases 列表页找不到 tag")
    return urllib.parse.unquote(m.group(1))

def latest_tag(repo):
    try:
        with fetch(f"https://github.com/{repo}/releases/latest") as r:
            tag = r.geturl().rstrip("/").split("/")[-1]
        if tag == "releases":  # 全 pre-release：回退取列表第一个
            tag = _first_release_tag(repo)
        return tag
    except Exception:
        return None

def _is_generic(text, name, repo):
    t = (text or "").strip()
    return (not t or "牛哥收藏" in t or "收藏应用" in t or "收藏托管" in t
            or t in (name, repo) or len(t) < 10)

def latest_assets(repo):
    with fetch(f"https://github.com/{repo}/releases/latest") as r:
        tag = r.geturl().rstrip("/").split("/")[-1]
    if tag == "releases":  # 全 pre-release：回退取列表第一个 tag
        tag = _first_release_tag(repo)
    with fetch(f"https://github.com/{repo}/releases/expanded_assets/{urllib.parse.quote(tag, safe='')}") as r:
        html = r.read().decode("utf-8", "ignore")
    urls = ["https://github.com" + u for u in
            re.findall(r'href="(/[^"]+/releases/download/[^"]+)"', html)]
    if not urls:
        raise RuntimeError(f"{repo} {tag} expanded_assets 无资产")
    return tag, urls

def head(url):
    req = urllib.request.Request(url, headers=UA, method="HEAD")
    with urllib.request.urlopen(req, timeout=60) as r:
        size = int(r.headers.get("Content-Length") or 0)
        lm = r.headers.get("Last-Modified")
    date = parsedate_to_datetime(lm).astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ") if lm else None
    return size, date

def remote_plist(url, size):
    """range 读 zip 中央目录，取出 Payload/*.app/Info.plist 解析。失败返回 {}。"""
    try:
        def rng(a, b):
            with fetch(url, {"Range": f"bytes={a}-{b}"}) as r:
                return r.read()
        tail = rng(max(0, size - 65557), size - 1)
        i = tail.rfind(b"PK\x05\x06")
        cd_size, cd_off = struct.unpack_from("<II", tail, i + 12)
        cd = rng(cd_off, cd_off + cd_size - 1)
        pos = 0
        while pos < len(cd):
            assert cd[pos:pos+4] == b"PK\x01\x02"
            method, csize = struct.unpack_from("<H", cd, pos + 10)[0], struct.unpack_from("<I", cd, pos + 20)[0]
            nlen, elen, clen = struct.unpack_from("<HHH", cd, pos + 28)
            lho = struct.unpack_from("<I", cd, pos + 42)[0]
            name = cd[pos+46:pos+46+nlen].decode()
            if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name):
                lh = rng(lho, lho + 29)
                ln, le = struct.unpack_from("<HH", lh, 26)
                data = rng(lho + 30 + ln + le, lho + 30 + ln + le + csize - 1)
                if method == 8:
                    data = zlib.decompress(data, -15)
                return plistlib.loads(data)
            pos += 46 + nlen + elen + clen
    except Exception as e:
        print(f"  plist 读取失败 {url}: {e}", file=sys.stderr)
    return {}

# 旧 index 里同 URL 的 sha256 沿用（expanded_assets 拿不到 digest）
old_sha = {}
out_path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent / "index.json"
if out_path.exists():
    try:
        old = json.loads(out_path.read_text())
        for sec in ("plugins", "ipas", "apps"):
            for e in old.get(sec, []):
                if e.get("downloadURL") and e.get("sha256"):
                    old_sha[e["downloadURL"]] = e["sha256"]
    except Exception:
        pass
# 新发版资产 expanded_assets 拿不到 digest，本地自检过的 sha 在此补齐
old_sha.setdefault("https://github.com/soci-art/3uFPSync-iOS/releases/download/v1.0.6/3uFPSync-iOS-1.0.6-unsigned.ipa", "f95529508f76613456ea3c97919addc9bd99a50d8f26d6ec74aef0412cdaaf17")
old_sha.setdefault(
    "https://github.com/dlyuanfen/github-store-ios/releases/download/v1.1.0/GitHubStore.ipa",
    "fe2677c0af57668109687dfe619c6fb3c761cad785e36c0a8632b75689d9168c")
old_sha.setdefault(
    "https://github.com/dlyuanfen/github-store-ios/releases/download/v1.1.1/GitHubStore.ipa",
    "a2627936cd55c93cd8f90ed010948452f331891f95094e672faabb7dd1960917")
old_sha.setdefault(
    "https://github.com/kolbicz/Cyanide-terminus/releases/download/beta-7/Cyanide-2.0.9-beta7.ipa",
    "abbd3d8c25ba7737fc1d942f7df1f4b6731b0675645533fcbcd7e41dd7a4a6b9")
old_sha.setdefault(
    "https://github.com/huami1314/mloc/releases/download/v1.4/MLoc.ipa",
    "92e1e632befd177ec66d2105d99124f60ff6fe6c2a8621c27a50bb8aa5370562")
old_sha.setdefault(
    "https://github.com/dlyuanfen/aixuexi-ios/releases/download/v1.3.0/Aixuexi.ipa",
    "5b91c51c8e9f732f775442773ab1244bf81e3b619697e5e05c1a3716e96836a7")
old_sha.setdefault(
    "https://github.com/dlyuanfen/aixuexi-ios/releases/download/v1.4.0/Aixuexi.ipa",
    "3364028376677c4460c126d52ae0b9c18d4557464e387fe1c4274b2a024cdefb")
old_sha.setdefault(
    "https://github.com/dlyuanfen/aixuexi-ios/releases/download/v1.4.1/Aixuexi.ipa",
    "61ebe99ac79988f61e3a16dd8502625d2c7c83d2fa218ba5b12fef2eed0490b8")
old_sha.setdefault(
    "https://github.com/dlyuanfen/aixuexi-ios/releases/download/v1.4.2/Aixuexi.ipa",
    "3ef0172d002a3a193cbf7e7149a463609200429391dfe45ca5ee18693b38ec2e")
old_sha.setdefault(
    "https://github.com/dlyuanfen/aixuexi-ios/releases/download/v1.4.3/Aixuexi.ipa",
    "8a21b077fe5620c814970c9c9642328d2eb033355fd8a9598ded9bf795f30365")
old_sha.setdefault(
    "https://github.com/dlyuanfen/yuedu/releases/download/v1.6.15/yuedu.ipa",
    "7f9ef91382f0c7ca330d6d25621a6c2853532e989595afba9ea0e98308b88c31")
old_sha.setdefault(
    "https://github.com/dlyuanfen/aixuexi-ios/releases/download/v1.5.0/Aixuexi.ipa",
    "632b2d07ba04a24d62c393de8fc81e51170a02167bde288189290f76399acd4b")
old_sha.setdefault(
    "https://github.com/dlyuanfen/hongguo/releases/download/v1.3.3/hongguo.ipa",
    "8515f61e1aebb2a2db365fbd37c588ea9d4dfa13d1fefdb73b1818735d618886")

old_sha.setdefault(
    "https://github.com/34306/jinsb/releases/download/2.7.0/jinsb.ipa",
    "a5b367decdc5200188dce352573f4608b6ce6b6a1377c5a6f6ea1e39dcf3163b")
old_sha.setdefault(
    "https://github.com/dlyuanfen/hongguo/releases/download/v1.3.3/hongguo.gnoixplugin",
    "777edaa7edb164ba93d570b5b53d78688007d45039a2fa8b4ee075c8def9913b")
old_sha.setdefault(
    "https://github.com/dlyuanfen/freeside-cn/releases/download/v1.0.2/Freeside.ipa",
    "650cc9b120f623414a17467ff5f87b174ab15457ce37bec1d9542ebdc868aad6")
old_sha.setdefault(
    "https://github.com/dlyuanfen/freeside-cn/releases/download/v1.0.2-build19/Freeside.ipa",
    "a5ca46b41aeb96a420522ae0fd2b7d5b6528047045a4b63959ef965f637837ca")

# 收藏条目中文说明覆盖：repo -> (subtitle, 描述, {版本: 更新说明})
COLLECTED_ICON = {
    "dlyuanfen/freeside-cn": "https://raw.githubusercontent.com/dlyuanfen/freeside-cn/main/Freeside/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
}
COLLECTED_META = {
    "dlyuanfen/freeside-cn": ("机端签名安装 · 中文界面", "汉化版：Freeside 全界面简体中文，机端 IPA 签名与安装工具。在 iPhone 上直接签名、安装 IPA，默认复用同一描述文件安装，不占额外 App ID 名额；描述文件过期放松，不用 7 天续签。支持软件源、资料库、更新与覆盖安装、卸载；安装前可改应用名、包名、版本号、替换图标、注入 dylib/deb 插件、移除扩展或 Watch 应用；可用免费或付费 Apple ID 在机端创建开发证书，也可导入已有证书文件；内置常用软件源、实时日志与注销桌面工具。发布包为未签名 IPA，需用自己的身份签名后安装，装好后把同一套证书与描述文件导入应用内；首次写入过期放松偏好后需重启一次手机，之后每次重启打开应用开启设备访问。目标系统 iOS 27.0.1，其他版本为实验性。当前源内为 1.0.2（构建 19）。", {
        "1.0.2": "新增功能：\n- 全界面简体中文：主页、应用、软件源、安装选项、证书与配对流程、错误提示与权限说明。\n- 更新检查指向本仓库。\n- 构建 19 设置页新增「清理缓存」：扫描并清理系统侧 ANE 克隆与临时残留，显示可清理大小，确认后删除；设备访问运行中会提示重启后再清理，不影响已装应用、证书与描述文件。\n问题修复：\n- 构建 18 修复系统数据持续增长：模型卸载成功后清理系统侧 ANE 克隆目录，清理结果写入日志。\n- 日志超过 5 MB 自动轮转，不再无限增长。\n- 安装结束自动删除重签包副本；启动时清理签名临时残留与超过一天的替换备份。\n- 资料库删除应用后，撤销窗口过期即删除对应 IPA 文件。",
    }),
    "34306/jinsb": ("插件注入与软件源", "jinsb：iOS 27 插件注入工具，支持软件源添加插件、向应用注入插件、内置去广告插件，注入效果持续到目标应用关闭。", {
        "2.7.0": "新增功能：\n- 最多同时注入 10 个应用，关闭的应用可再次注入。\n- 脚本 setPref() 在独立运行时也可用，超过 192KB 的脚本也可独立保留。\n- 插件源支持用 Logos 编写插件。\n问题修复：\n- 键盘插件不再导致键盘进程数秒后结束。\n- 关闭 ClipLog 且其列表打开时，SpringBoard 不再崩溃。\n- 更新已关闭的插件后保持关闭状态。\n- 系统自带应用在注入前直接拒绝。\n- 后台启动超时自动重试；插件运行时注销桌面更可靠。",
    }),
}

plugins, ipas, apps = [], [], []

def add_ipa(repo, name, url, developer, meta=None, app_entry=None, tag=None, changelog_hint=""):
    size, date = head(url)
    filename = url.rsplit("/", 1)[-1]
    subtitle_m, desc_m = repo_meta(repo)
    notes = changelog_hint or release_notes(repo, tag or latest_tag(repo))
    if app_entry:  # 官方源条目：版本/bundle/icon 以官方为准，说明空/套话才补
        ver = (app_entry.get("versions") or [{}])[0].get("version") or app_entry.get("version")
        bundle = app_entry["bundleIdentifier"]
        changelog = app_entry.get("versionDescription") or notes
        if _is_generic(app_entry.get("subtitle"), name, repo) and subtitle_m:
            app_entry["subtitle"] = subtitle_m
        if _is_generic(app_entry.get("localizedDescription"), name, repo) and desc_m:
            app_entry["localizedDescription"] = desc_m
        app_entry["versionDescription"] = changelog
        if app_entry.get("versions"):
            app_entry["versions"][0]["localizedDescription"] = changelog
        apps.append(app_entry)
    else:
        pl = remote_plist(url, size)
        bundle = pl.get("CFBundleIdentifier") or f"unknown.{repo.replace('/', '.').lower()}"
        ver = pl.get("CFBundleShortVersionString")
        changelog = notes
        _cm = COLLECTED_META.get(repo)
        if _cm:
            subtitle_m, desc_m = _cm[0], _cm[1]
            if ver in _cm[2]:
                changelog = _cm[2][ver]
        subtitle, desc, icon, tint, category, min_os, build, actual, privacy = meta or (
            subtitle_m or name, desc_m or f"{name}（{repo}），来自作者 GitHub Release。",
            f"https://github.com/{repo.split('/')[0]}.png", "0A84FF", "utilities",
            pl.get("MinimumOSVersion") or "16.0", pl.get("CFBundleVersion") or "1", None,
            {k: v for k, v in pl.items() if k.startswith("NS") and k.endswith("UsageDescription")})
        if repo in COLLECTED_ICON:
            icon = COLLECTED_ICON[repo]
        if pl.get("CFBundleVersion"):  # build 以包内 Info.plist 为准，APP_META 仅作兜底
            build = pl["CFBundleVersion"]
        if meta and desc_m and desc_m not in desc:  # 自有条目：原简介 + README 首段
            desc = (desc + "\n" + desc_m)[:1000]
        ver = actual or ver
        apps.append({
            "name": name, "bundleIdentifier": bundle, "developerName": developer,
            "subtitle": subtitle, "localizedDescription": desc, "iconURL": icon,
            "tintColor": tint, "category": category,
            "version": ver, "versionDate": date, "versionDescription": changelog,
            "downloadURL": url, "size": size, "sha256": old_sha.get(url),
            "versions": [{"version": ver, "buildVersion": str(build), "date": date,
                          "localizedDescription": changelog, "downloadURL": url,
                          "size": size, "sha256": old_sha.get(url), "minOSVersion": min_os}],
            "appPermissions": {"entitlements": [], "privacy": privacy},
        })
    ipas.append({"id": bundle, "name": name, "filename": filename, "version": ver,
                 "fileSize": size, "sha256": old_sha.get(url), "downloadURL": url,
                 "updatedAt": date, "changelog": changelog or release_notes(repo, tag)})
    print(f"  {name} {ver} {size}B")

# 置顶插件：自动跟随上游最新 Release（有更新就更新），排 plugins 第一位
try:
    _repo, _name, _pid, _entry = TOP_PLUGIN
    print(_repo)
    _tag, _urls = latest_assets(_repo)
    _url = next(u for u in _urls if u.endswith(".gnoixplugin"))
    _size, _date = head(_url)
    _sha = old_sha.get(_url)
    if not _sha:  # 新版资产 expanded_assets 拿不到 digest，整包下载算 sha（插件包小）
        _h = hashlib.sha256()
        with fetch(_url) as _r:
            for _chunk in iter(lambda: _r.read(1 << 20), b""):
                _h.update(_chunk)
        _sha = _h.hexdigest()
    plugins.append({"id": _pid, "name": _name, "filename": _url.rsplit("/", 1)[-1],
                    "version": _tag.lstrip("v"), "description": repo_meta(_repo)[1],
                    "apiVersion": 1, "entryClass": _entry, "fileSize": _size,
                    "sha256": _sha, "downloadURL": _url, "updatedAt": _date,
                    "changelog": release_notes(_repo, _tag)})
    print(f"  置顶插件 {_name} {_tag.lstrip('v')}")
except Exception as e:
    print(f"  置顶插件拉取失败: {e}", file=sys.stderr)

for repo, name, plugin, bundle in OWN:
    print(repo)
    tag, urls = latest_assets(repo)
    version = tag.lstrip("v")
    changelog = ""
    plugin_sha = {}
    try:  # IPA sha 从 update-ipa.json 取（imusic 有此通道）
        upd_ipa = get_json(f"https://raw.githubusercontent.com/{repo}/main/update-ipa.json")
        if upd_ipa.get("downloadURL") and upd_ipa.get("sha256"):
            old_sha[upd_ipa["downloadURL"]] = upd_ipa["sha256"]
    except Exception:
        pass
    if plugin:
        try:
            upd = get_json(f"https://raw.githubusercontent.com/{repo}/main/update.json")
            changelog = upd.get("changelog") or ""
            # 1.6.5：插件 sha 从 update.json 取，空 sha 会让插件源客户端不显示该插件
            if upd.get("downloadURL") and upd.get("sha256"):
                plugin_sha[upd["downloadURL"]] = upd["sha256"]
        except Exception:
            pass
    for url in urls:
        fn = url.rsplit("/", 1)[-1]
        if fn.endswith(".gnoixplugin") and plugin:
            size, date = head(url)
            plugins.append({"id": plugin[0], "name": name, "filename": fn, "version": version,
                            "description": repo_meta(repo)[1],
                            "apiVersion": 1, "entryClass": plugin[1], "fileSize": size,
                            "sha256": plugin_sha.get(url) or old_sha.get(url), "downloadURL": url,
                            "updatedAt": date, "changelog": changelog})
            print(f"  插件 {name} {version}")
        elif fn.endswith(".ipa") and bundle:
            add_ipa(repo, name, url, "牛哥 (dlyuanfen)", meta=APP_META[repo], tag=tag, changelog_hint=changelog)

for repo, name, prefer, source_url in COLLECTED:
    print(repo)
    try:
        if source_url:
            entry = get_json(source_url)["apps"][0]
            # 红果独立版 source.json 是旧格式，补齐 AltStore 字段
            if "versions" not in entry:
                entry = {
                    "name": entry["name"], "bundleIdentifier": entry["bundleIdentifier"],
                    "developerName": repo.split("/")[0], "subtitle": name,
                    "localizedDescription": entry.get("versionDescription") or name,
                    "iconURL": entry.get("iconURL"), "tintColor": entry.get("tintColor") or "0A84FF",
                    "category": "entertainment", "version": entry["version"],
                    "versionDate": entry.get("versionDate"),
                    "versionDescription": entry.get("versionDescription") or "",
                    "downloadURL": entry["downloadURL"], "size": int(entry["size"]),
                    "sha256": entry.get("sha256"),
                    "versions": [{"version": entry["version"], "buildVersion": str(entry.get("build") or "1"),
                                  "date": entry.get("versionDate"),
                                  "localizedDescription": entry.get("versionDescription") or "",
                                  "downloadURL": entry["downloadURL"], "size": int(entry["size"]),
                                  "sha256": entry.get("sha256"),
                                  "minOSVersion": entry.get("minimumOSVersion") or "16.0"}],
                    "appPermissions": {"entitlements": [], "privacy": {}},
                }
            dl = entry.get("downloadURL") or entry["versions"][0]["downloadURL"]
            entry.setdefault("downloadURL", dl)
            entry.setdefault("size", entry["versions"][0].get("size"))
            entry.setdefault("version", entry["versions"][0].get("version"))
            entry.setdefault("versionDate", entry["versions"][0].get("date"))
            add_ipa(repo, entry["name"], dl, repo.split("/")[0], app_entry=entry, tag=latest_tag(repo))
        else:
            tag, urls = latest_assets(repo)
            ipas_url = [u for u in urls if u.endswith(".ipa")]
            if not ipas_url:  # 最新版只有 zip 时回退到最近带 .ipa 的 Release（如 3uFPSync）
                rels = get_json(f"https://api.github.com/repos/{repo}/releases?per_page=10")
                for rel in rels:
                    cand = [a["browser_download_url"] for a in rel.get("assets", [])
                            if a["name"].endswith(".ipa")]
                    if cand:
                        tag, ipas_url = rel["tag_name"], cand
                        break
            url = next((u for u in ipas_url if prefer and prefer in u), ipas_url[0])
            add_ipa(repo, name, url, repo.split("/")[0], tag=tag)
    except Exception as e:
        print(f"  跳过 {repo}: {e}", file=sys.stderr)

# 托管收藏（香色闺阁/源阅读）：排在收藏区，AltGallery 全量之前
for h in HOSTED:
    date = "2026-12-24T14:40:00Z"
    apps.append({
        "name": h["name"], "bundleIdentifier": h["bundleIdentifier"],
        "developerName": h["developerName"], "subtitle": h["subtitle"],
        "localizedDescription": h["localizedDescription"], "iconURL": h["iconURL"],
        "tintColor": h["tintColor"], "category": h["category"],
        "version": h["version"], "versionDate": date,
        "versionDescription": h["localizedDescription"],
        "downloadURL": h["downloadURL"], "size": h["size"], "sha256": h["sha256"],
        "versions": [{"version": h["version"], "buildVersion": h["buildVersion"],
                      "date": date, "localizedDescription": h["localizedDescription"],
                      "downloadURL": h["downloadURL"], "size": h["size"],
                      "sha256": h["sha256"], "minOSVersion": h["minOSVersion"]}],
        "appPermissions": {"entitlements": [], "privacy": h["privacy"]},
    })
    ipas.append({"id": h["bundleIdentifier"], "name": h["name"],
                 "filename": h["downloadURL"].rsplit("/", 1)[-1],
                 "version": h["version"], "fileSize": h["size"],
                 "sha256": h["sha256"], "downloadURL": h["downloadURL"],
                 "updatedAt": date, "changelog": h["localizedDescription"]})
    print(f"  托管 {h['name']} {h['version']}")

# AltGallery 全合并：收藏在前（OWN+COLLECTED+FAVORITES_ALT），其余 Alt 应用在后，按 bundle 去重
try:
    alt_apps = get_json(ALTGALLERY_URL).get("apps", [])
except Exception as e:
    print(f"  AltGallery 拉取失败: {e}", file=sys.stderr)
    alt_apps = []
alt_by_bundle = {a["bundleIdentifier"]: a for a in alt_apps}
OWN_ICON_NAMES = {"imusic", "阅读", "GitHub 商店", "爱学习"} | {h["name"] for h in HOSTED}
for a in apps:  # 补图标：只替换作者头像占位，自己的/托管的/官方源真实图标不覆盖
    # （imusic 与 Antunes 同 bundle，曾被 AltGallery 上游图标覆盖）
    if a["name"] in OWN_ICON_NAMES:
        continue
    if re.fullmatch(r"https://github\.com/[^/]+\.png", a.get("iconURL") or ""):
        alt = alt_by_bundle.get(a["bundleIdentifier"])
        if alt and alt.get("iconURL"):
            a["iconURL"] = alt["iconURL"]

def add_alt(entry):
    v = (entry.get("versions") or [{}])[0]
    dl = v.get("downloadURL") or entry.get("downloadURL")
    if not dl:
        return
    entry.setdefault("downloadURL", dl)
    entry.setdefault("size", v.get("size"))
    entry.setdefault("version", v.get("version"))
    entry.setdefault("versionDate", v.get("date"))
    entry.setdefault("versionDescription", v.get("localizedDescription") or "")
    entry.setdefault("appPermissions", {"entitlements": [], "privacy": {}})
    apps.append(entry)
    ipas.append({"id": entry["bundleIdentifier"], "name": entry["name"],
                 "filename": dl.rsplit("/", 1)[-1], "version": v.get("version"),
                 "fileSize": v.get("size"), "sha256": v.get("sha256"),
                 "downloadURL": dl, "updatedAt": v.get("date"),
                 "changelog": v.get("localizedDescription") or ""})
    print(f"  Alt {entry['name']} {v.get('version')}")

seen = {a["bundleIdentifier"] for a in apps}
alt_by_name = {a["name"]: a for a in alt_apps}
for name in FAVORITES_ALT:
    entry = alt_by_name.get(name)
    if entry and entry["bundleIdentifier"] not in seen:
        seen.add(entry["bundleIdentifier"])
        add_alt(entry)
for entry in alt_apps:
    if entry["bundleIdentifier"] not in seen:
        seen.add(entry["bundleIdentifier"])
        add_alt(entry)

# 置顶排序：PINNED_BUNDLES 按顺序排到最前，其余保持原序
for bundle in reversed(PINNED_BUNDLES):
    apps.sort(key=lambda a: a["bundleIdentifier"] != bundle)
    ipas.sort(key=lambda a: a["id"] != bundle)

# 图标一律直连原始地址，不走图片代理（wsrv.nl 代理在牛哥手机商店里全灰，2026-12-24）

now = datetime.now(timezone(timedelta(hours=8))).isoformat(timespec="seconds")
out = {"name": "牛哥的插件源", "identifier": "com.dlyuanfen.source",
       "subtitle": "imusic / 阅读 / 红果 / GitHub 商店 / 爱学习 + 收藏应用",
       "description": "牛哥的插件与 IPA 订阅源：Gnoix 插件看 plugins，AltStore/SideStore 看 apps，同一链接通用。收藏应用来自各作者 GitHub Release。",
       "iconURL": APP_META["dlyuanfen/github-store-ios"][2], "tintColor": "0A84FF",
       "sourceURL": SOURCE_URL, "updatedAt": now,
       "apps": apps, "news": [], "plugins": plugins, "ipas": ipas}
out_path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n")
print(f"{out_path}: {len(plugins)} plugins, {len(ipas)} ipas, {len(apps)} altstore apps")
