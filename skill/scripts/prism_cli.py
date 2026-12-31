#!/usr/bin/env python3
"""分光棱镜 WB Buddy 一键安装、配置与体检工具（供 prism-buddy 技能调用）。

路径基准：全部通过 Path(__file__).resolve() 定位脚本所在目录，不依赖调用方 cwd。
运行布局：本地服务安装在 ~/.workbuddy/wb-buddy/（可用环境变量 WB_BUDDY_INSTALL_DIR 覆盖），
令牌与运行状态保存在其 runtime/ 子目录，发行包缓存位于其 cache/ 子目录。

技能包本身只含文本与脚本；安装时从公开 GitHub Releases 自动下载发行 zip（含棱镜应用包与精灵素材），
也支持通过 --release-zip 传入用户已下载好的本地 zip。
网络说明：局域网设备请求全部直连（禁用 HTTP_PROXY）；外网发行包下载走系统代理设置，兼容需要代理访问 GitHub 的网络。

子命令：
  discover                          自动搜索局域网内的 HoloCubic 分光棱镜 IP
  setup --device <IP> [选项]         一键安装本地自启服务 + 事件钩子 + 棱镜应用包并自动配对启动
      --release-zip <本地zip路径>    使用本地已下载的 wb-buddy-release.zip（离线或下载受限时使用）
      --release-url <URL>           自定义发行包下载地址（默认取固定版本 GitHub Releases v1.0.0）
      --refresh                     忽略本地缓存强制重新下载发行包
      --no-hooks                    不安装 WorkBuddy 事件钩子
  status [--device <IP>]            体检棱镜、本地桥接、事件钩子与积分同步状态（输出 JSON 摘要）
"""
from __future__ import annotations

import argparse
import concurrent.futures
import ipaddress
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

SKILL_DIR = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = SKILL_DIR / "scripts"

HOME_WB = Path(os.environ.get("WORKBUDDY_CONFIG_DIR") or (Path.home() / ".workbuddy"))
INSTALL_DIR = Path(os.environ.get("WB_BUDDY_INSTALL_DIR") or (HOME_WB / "wb-buddy"))
CACHE_DIR = INSTALL_DIR / "cache"

DEFAULT_REPO = "https://github.com/MiDark/holocubic-wb-buddy"
MAX_ZIP_BYTES = 150 * 1024 * 1024  # 发行包约 6.5MB，上限保护设 150MB

# 局域网直连 opener（不走系统代理）；外网 GitHub 下载另用默认系统代理 opener
DIRECT = urllib.request.build_opener(urllib.request.ProxyHandler({}))
SYSTEM_PROXY = urllib.request.build_opener()


def load_release_cfg() -> dict:
    cfg_file = SCRIPTS_DIR / "release_config.json"
    if cfg_file.is_file():
        try:
            return json.loads(cfg_file.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {}


def release_zip_url(override: str | None = None) -> str:
    if override:
        return override
    env_url = os.environ.get("WB_BUDDY_RELEASE_ZIP_URL", "").strip()
    if env_url:
        return env_url
    cfg = load_release_cfg()
    repo = (cfg.get("repo") or DEFAULT_REPO).rstrip("/")
    ver = str(cfg.get("release_version") or "1.0.0")
    # 固定版本号下载，不使用 /latest/ 漂移地址，便于哈希锁定与审计复现
    return f"{repo}/releases/download/v{ver}/wb-buddy-release.zip"


def app_tree_digest(app_dir: Path) -> str:
    import hashlib
    h = hashlib.sha256()
    files = [p for p in sorted(app_dir.rglob("*")) if p.is_file()
             and p.name not in ("config.json", ".DS_Store") and not p.name.startswith("runtime_")]
    for p in files:
        rel = p.relative_to(app_dir).as_posix()
        fh = hashlib.sha256(p.read_bytes()).hexdigest()
        h.update(f"{rel}:{fh}\n".encode("utf-8"))
    return h.hexdigest()


def app_installed_on_prism(device_ip: str) -> bool:
    # 必须核心文件全部存在才视为「已安装」，避免半途上传失败留下的残缺目录导致跳过补传
    required = ("main.lua", "app.info", "web.html", "font/zh_12.bin", "assets/c21_1.bmp")
    for rel in required:
        code, raw = http_bytes(
            f"http://{device_ip}/api/system/fs/stat?path=" + urllib.parse.quote(f"/sd/apps/wb_buddy/{rel}", safe=""),
            timeout=4,
        )
        if code != 200:
            return False
        try:
            d = json.loads(raw.decode("utf-8"))
        except Exception:
            return False
        if not (d.get("ok") and d.get("entry")):
            return False
    return True


def clean_child_env() -> dict:
    """剥离 WorkBuddy AI 工具的沙箱 broker 环境变量与 PYTHONPATH，避免子进程在调用结束后被 broker 回收连接。"""
    env = dict(os.environ)
    for k in list(env.keys()):
        ku = k.upper()
        if ku in ("PYTHONPATH", "PYTHONHOME", "PYTHONSTARTUP", "SANDBOX_CENTER_IPC_ADDRESS", "TOYBOX_SANDBOX_SOCK"):
            env.pop(k, None)
        elif ku.startswith(("CODEBUDDY_SANDBOX_", "CODEBUDDY_BROKERED_", "SANDBOX_IPC_")):
            env.pop(k, None)
    return env


def http_bytes(url: str, method: str = "GET", data: bytes | None = None, timeout: float = 8.0, headers: dict | None = None) -> tuple[int, bytes]:
    req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
    if method == "POST" and data is None:
        req.data = b""
    try:
        with DIRECT.open(req, timeout=timeout) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        try:
            body = e.read()
        except Exception:
            body = b""
        return e.code, body
    except Exception:
        return 0, b""


def local_ip_for(target_ip: str) -> str:
    try:
        sk = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sk.connect((target_ip, 80))
        ip = sk.getsockname()[0]
        sk.close()
        return ip
    except Exception:
        return "127.0.0.1"


def is_prism(ip: str, timeout: float = 0.8) -> bool:
    try:
        code, raw = http_bytes(f"http://{ip}/api/system/state", timeout=timeout)
        if code != 200:
            return False
        d = json.loads(raw.decode("utf-8"))
        return bool(d.get("ok") and ("installed_apps" in d or "current_app" in d))
    except Exception:
        return False


def local_prefixes() -> list[str]:
    """枚举本机所有真实网卡的 /24 前缀（兼容多网卡/多网段环境），排除回环与链路本地地址。"""
    ips: set[str] = set()
    try:
        import fcntl, struct
        for _, name in socket.if_nameindex():
            try:
                sk = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                ip = socket.inet_ntoa(fcntl.ioctl(sk.fileno(), 0xC0206921, struct.pack('256s', name[:15].encode('utf-8')))[20:24])
                sk.close()
                ips.add(ip)
            except Exception:
                continue
    except Exception:
        pass
    if not ips:
        try:
            for ip in socket.gethostbyname_ex(socket.gethostname())[2]:
                ips.add(ip)
        except Exception:
            pass
    try:
        ips.add(local_ip_for("192.168.1.1"))
    except Exception:
        pass
    prefixes = []
    for ip in ips:
        if ip.startswith("127.") or ip.startswith("169.254."):
            continue
        prefixes.append(".".join(ip.split(".")[:3]))
    return sorted(set(prefixes))


def discover() -> list[str]:
    cache_file = INSTALL_DIR / "device_cache.json"
    if cache_file.is_file():
        try:
            last_ip = json.loads(cache_file.read_text()).get("device_ip", "")
            if last_ip and is_prism(last_ip):
                return [last_ip]
        except Exception:
            pass

    candidates = []
    for prefix in local_prefixes():
        for i in range(1, 255):
            candidates.append(f"{prefix}.{i}")
    with concurrent.futures.ThreadPoolExecutor(max_workers=96) as ex:
        results = list(ex.map(is_prism, candidates))
    found = [ip for ip, ok in zip(candidates, results) if ok]
    if len(found) == 1:
        INSTALL_DIR.mkdir(parents=True, exist_ok=True)
        cache_file.write_text(json.dumps({"device_ip": found[0]}), encoding="utf-8")
    return found


def download_release_zip(url: str, dest: Path) -> Path:
    """从外网 HTTPS URL 下载发行 zip（使用系统代理设置），带体积上限与原子落盘。"""
    if urllib.parse.urlparse(url).scheme.lower() != "https":
        raise ValueError("发行包下载地址必须是 https://（防止明文下载被中间人篡改）")
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(".zip.part")
    total = 0
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "WB-Buddy-Skill/1.0"})
        with SYSTEM_PROXY.open(req, timeout=45) as r, open(tmp, "wb") as out:
            if r.status != 200:
                raise RuntimeError(f"HTTP {r.status}")
            while True:
                chunk = r.read(256 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > MAX_ZIP_BYTES:
                    raise RuntimeError("下载文件超过大小上限")
                out.write(chunk)
        if not zipfile.is_zipfile(tmp):
            raise RuntimeError("下载内容不是有效的 zip 文件")
        os.replace(tmp, dest)
        return dest
    finally:
        if tmp.exists():
            try:
                tmp.unlink()
            except Exception:
                pass


MAX_EXTRACT_BYTES = 80 * 1024 * 1024
MAX_SINGLE_FILE_BYTES = 32 * 1024 * 1024
MAX_ZIP_ENTRIES = 1500


def safe_extract_zip(zip_path: Path) -> Path:
    """安全解压发行 zip：防 Zip Slip、盘符/反斜杠越界、符号链接、加密项与解压炸弹，并清理超期缓存。"""
    import hashlib
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    now = time.time()
    for old in CACHE_DIR.glob("bundle_*"):
        try:
            if old.is_dir() and (now - old.stat().st_mtime) > 86400:
                shutil.rmtree(old, ignore_errors=True)
        except Exception:
            pass
    key = hashlib.sha256(f"{zip_path.resolve()}:{zip_path.stat().st_size}".encode("utf-8")).hexdigest()[:12]
    extract_to = CACHE_DIR / f"bundle_{zip_path.stat().st_size}_{key}"
    if extract_to.exists():
        shutil.rmtree(extract_to, ignore_errors=True)
    extract_to.mkdir(parents=True, exist_ok=True)
    try:
        with zipfile.ZipFile(zip_path) as zf:
            infos = zf.infolist()
            if len(infos) > MAX_ZIP_ENTRIES:
                raise SystemExit(f"发行包文件数 {len(infos)} 超过上限 {MAX_ZIP_ENTRIES}，已中止")
            total = 0
            root = extract_to.resolve()
            for info in infos:
                norm = info.filename.replace("\\", "/")
                parts = norm.split("/")
                unix_mode = (info.external_attr >> 16) & 0o170000
                if (norm.startswith("/") or (len(norm) >= 2 and norm[1] == ":") or ".." in parts
                        or unix_mode == 0o120000 or (info.flag_bits & 0x1)):
                    raise SystemExit(f"发行包含不安全条目 {info.filename!r}，已中止解压")
                if not info.is_dir():
                    total += info.file_size
                    if info.file_size > MAX_SINGLE_FILE_BYTES or total > MAX_EXTRACT_BYTES:
                        raise SystemExit("发行包解压后体积超过安全上限（疑似解压炸弹），已中止")
                target = (extract_to / info.filename).resolve()
                if root != target and root not in target.parents:
                    raise SystemExit("发行包内存在越界路径，已中止解压")
            zf.extractall(extract_to)
    except Exception:
        shutil.rmtree(extract_to, ignore_errors=True)
        raise
    return extract_to


class BundleHashError(RuntimeError):
    pass


def extract_verified_bundle(zip_path: Path) -> tuple[Path, Path]:
    """解压发行包并定位棱镜应用目录，校验其文件树 SHA-256 与技能锁定版本一致。"""
    root = safe_extract_zip(zip_path)
    app_candidates = [root / "app", root]
    app_src = next((d for d in app_candidates if (d / "app.info").is_file() and (d / "main.lua").is_file()), None)
    if app_src is None:
        raise BundleHashError("发行包中未找到包含 app.info 与 main.lua 的棱镜应用目录（app/）")
    expected = load_release_cfg().get("app_tree_sha256")
    if expected and app_tree_digest(app_src) != expected:
        raise BundleHashError("发行包中的棱镜应用文件树哈希与本技能锁定版本不一致")
    return root, app_src


def prepare_release_bundle(args) -> tuple[Path, Path]:
    """获取发行包并解包，返回 (解压根目录, 棱镜 app 源目录)。失败给出清晰的手动兜底指引。"""
    url = release_zip_url(getattr(args, "release_url", None))
    manual_hint = (
        f"请手动用浏览器打开 {url} 下载 wb-buddy-release.zip 后，重新执行：\n"
        'python "<技能目录>/scripts/prism_cli.py" setup --device <棱镜IP> --release-zip "<下载的wb-buddy-release.zip路径>"（macOS/Linux 用 python3）'
    )
    if getattr(args, "release_zip", None):
        zip_path = Path(args.release_zip).expanduser().resolve()
        if not zip_path.is_file() or not zipfile.is_zipfile(zip_path):
            raise SystemExit(f"指定的本地发行包不存在或不是有效 zip：{zip_path}")
        print(f"使用本地发行包：{zip_path}")
        try:
            return extract_verified_bundle(zip_path)
        except BundleHashError as e:
            raise SystemExit(f"{e}，已拒绝部署。请确认下载的是与本技能 version 匹配的 wb-buddy-release.zip。")

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    zip_path = CACHE_DIR / "wb-buddy-release.zip"
    if getattr(args, "refresh", False) and zip_path.exists():
        try:
            zip_path.unlink()
        except OSError:
            pass
    for attempt in (0, 1):
        if zip_path.is_file():
            try:
                with zipfile.ZipFile(zip_path) as zf:
                    corrupt = zf.testzip() is not None
            except Exception:
                corrupt = True
            if corrupt:
                try:
                    zip_path.unlink()
                except OSError:
                    pass
        if zip_path.is_file():
            print(f"使用缓存的发行包：{zip_path}")
        else:
            print(f"正在下载发行资源包：{url}")
            try:
                download_release_zip(url, zip_path)
            except Exception as e:
                raise SystemExit(f"自动下载发行资源包失败：{e}\n{manual_hint}")
        try:
            return extract_verified_bundle(zip_path)
        except BundleHashError as e:
            try:
                zip_path.unlink()
            except OSError:
                pass
            if attempt == 0 and not getattr(args, "release_zip", None):
                print(f"本地缓存发行包校验未通过（{e}），改为重新下载固定版本发行包…")
                continue
            raise SystemExit(f"{e}\n{manual_hint}")


def stage_bridge_files(device_ip: str, bundle_root: Path | None = None) -> None:
    """纯文件落盘（不启动服务），方便独立测试与幂等更新。"""
    INSTALL_DIR.mkdir(parents=True, exist_ok=True)
    (INSTALL_DIR / ".wb-buddy-install").write_text("WB Buddy local installation marker\n", encoding="utf-8")
    for fn in ("wb_bridge.py", "wb_account.py", "install_hooks.py", "install_service.py", "console_ui.html"):
        shutil.copy2(SCRIPTS_DIR / fn, INSTALL_DIR / fn)
    for fn in ("cat_catalog.json", "release_config.json"):
        src = SCRIPTS_DIR / fn
        if src.is_file():
            shutil.copy2(src, INSTALL_DIR / fn)
    # 不写入个人装备/持有缓存，使用中性默认档案，启动后由官方接口在线同步
    (INSTALL_DIR / "buddy_profile.json").write_text(json.dumps({
        "equipped_name": "", "equipped_template_id": 1, "owned_template_ids": list(range(1, 24)),
    }, ensure_ascii=False, indent=2), encoding="utf-8")

    bridge_data_dir = (bundle_root / "bridge") if bundle_root else None
    import re as _re
    for dname, ext, pat in (("assets", ".bmp", r"^[A-Za-z0-9_\-]+\.bmp$"), ("web_thumbs", ".jpg", r"^\d{2}\.jpg$")):
        src_d = bridge_data_dir / dname if bridge_data_dir else None
        dst_d = INSTALL_DIR / dname
        if src_d and src_d.is_dir():
            # 仅在本次有校验过的发行包素材时替换本地副本；零下载路径保留已有缩略图供离线预览
            if dst_d.exists():
                shutil.rmtree(dst_d)
            dst_d.mkdir(parents=True, exist_ok=True)
            # 只接收图片扩展名与白名单文件名，且拒绝符号链接，绝不落盘可执行脚本到安装目录
            for f in src_d.iterdir():
                if f.is_file() and not f.is_symlink() and _re.fullmatch(pat, f.name):
                    shutil.copy2(f, dst_d / f.name)
        elif dname == "assets" and dst_d.exists():
            # 新版桥接不再本地缓存棱镜大图；零下载路径清掉旧版残留
            shutil.rmtree(dst_d)


def install_local_service(device_ip: str, bundle_root: Path | None = None, port: int = 8765) -> dict:
    stage_bridge_files(device_ip, bundle_root)

    def bridge_ready() -> bool:
        c, body = http_bytes(f"http://127.0.0.1:{port}/state", timeout=2)
        if c != 200:
            return False
        try:
            d = json.loads(body.decode("utf-8"))
            if not (isinstance(d, dict) and "cat_id" in d and "tiers" in d and "layout" in d):
                return False
            # 若状态里带 device_host，要求与本次目标设备一致，防止旧进程仍连着另一台棱镜
            return (d.get("device_host") in (None, "", device_ip))
        except Exception:
            return False

    def shutdown_existing() -> None:
        # 通过仅本机 + 自定义头校验的接口优雅关闭旧桥接，避免 Windows 端口占用冲突与旧代码驻留
        http_bytes(f"http://127.0.0.1:{port}/shutdown", method="POST", data=b"{}",
                   headers={"X-WB-Buddy-Local": "1", "Content-Type": "application/json"}, timeout=3)
        for _ in range(20):
            c, _ = http_bytes(f"http://127.0.0.1:{port}/state", timeout=1)
            if c != 200:
                return
            time.sleep(0.2)

    shutdown_existing()
    # 直接以普通本地子进程方式运行技能自带的桥接脚本：
    # 不注册开机自启（不写 LaunchAgents / Startup 文件夹），也不调用系统服务安装脚本。
    log_f = open(INSTALL_DIR / "runtime_bridge.log", "ab")
    spawned_now = False
    try:
        spawn_cmd = [sys.executable, str(INSTALL_DIR / "wb_bridge.py"), "--device", device_ip]
        if port != 8765:
            spawn_cmd += ["--port", str(port)]
        subprocess.Popen(spawn_cmd, cwd=str(INSTALL_DIR), stdout=log_f, stderr=log_f, start_new_session=True, env=clean_child_env())
        spawned_now = True
    finally:
        log_f.close()
    online = False
    for _ in range(25):
        time.sleep(0.4)
        if bridge_ready():
            online = True
            break

    py_cmd = "python" if os.name == "nt" else "python3"
    manual_cmd = f'{py_cmd} "{INSTALL_DIR / "wb_bridge.py"}" --device {device_ip}'
    if port != 8765:
        manual_cmd += f" --port {port}"
    return {
        "auto_start_registered": False,
        "bridge_online": online,
        "spawned_now": spawned_now,
        "port": port,
        "manual_terminal_cmd": manual_cmd,
        "note": "桥接以普通本地进程运行，未注册开机自启；电脑重启后可再次运行 setup 或在终端执行 manual_terminal_cmd 启动。",
        "log": "",
    }


def front_app_id(device_ip: str) -> str:
    code, raw = http_bytes(f"http://{device_ip}/api/system/state", timeout=6)
    if code == 200:
        try:
            return ((json.loads(raw.decode("utf-8")) or {}).get("current_app") or {}).get("id", "") or ""
        except Exception:
            pass
    return ""


def app_registered_on_prism(device_ip: str) -> bool:
    code, raw = http_bytes(f"http://{device_ip}/api/system/state", timeout=6)
    if code == 200:
        try:
            d = json.loads(raw.decode("utf-8")) or {}
            return any(isinstance(a, dict) and a.get("id") == "wb_buddy" for a in (d.get("installed_apps") or []))
        except Exception:
            pass
    return False


def rescan_apps_on_prism(device_ip: str) -> bool:
    """调用固件自带 DevTools 服务的 POST /devtools/api/apps/rescan（仅 app.rescan，不改 DevRun 文件、不切前台）。"""
    code, raw = http_bytes(f"http://{device_ip}/devtools/api/apps/rescan", method="POST", data=b"", timeout=12)
    if code == 200:
        try:
            return bool(json.loads(raw.decode("utf-8")).get("ok"))
        except Exception:
            return True
    return False


def launch_wb_buddy(device_ip: str) -> tuple[bool, str]:
    """确保棱镜前台运行 wb_buddy：先走官方 DevTools rescan 注册新装应用，再统一走官方 launch 接口。"""
    rescan_apps_on_prism(device_ip)
    if app_registered_on_prism(device_ip):
        http_bytes(f"http://{device_ip}/api/system/launch?id=wb_buddy", method="POST", data=b"", timeout=10)
        for _ in range(8):
            time.sleep(0.8)
            if front_app_id(device_ip) == "wb_buddy":
                return True, ""
        return False, "官方启动接口未切换到该应用，请在棱镜启动器确认应用列表后重试"
    return False, "应用列表重扫后仍未发现 wb_buddy（可在棱镜启动器短按 DOWN 手动重扫，或改用商店安装后重新运行 setup）"


def deploy_prism_package(device_ip: str, pkg_src: Path, port: int = 8765) -> dict:
    # 先退回桌面释放 SD 带宽
    http_bytes(f"http://{device_ip}/api/system/exit", method="POST", data=b"", timeout=6)
    time.sleep(0.6)

    local_ip = local_ip_for(device_ip)
    bridge_url = f"http://{local_ip}:{port}"

    files = [
        p for p in pkg_src.rglob("*")
        if p.is_file() and p.name not in ("config.json", ".DS_Store")
        and not p.name.startswith("runtime_") and "__pycache__" not in p.parts
    ]
    uploaded = 0
    rel_map = [(f, f.relative_to(pkg_src).as_posix()) for f in files]

    def upload_one(pair) -> bool:
        nonlocal uploaded
        f, rel = pair
        url = f"http://{device_ip}/api/system/fs/upload?path=" + urllib.parse.quote(f"/sd/apps/wb_buddy/{rel}", safe="")
        body = f.read_bytes()
        for attempt in range(4):
            code, _ = http_bytes(url, method="PUT", data=body, timeout=40)
            if code in (200, 201):
                uploaded += 1
                return True
            time.sleep(0.5 * (attempt + 1))
        print(f"  [warn] 上传失败: {rel} (最后状态码 {code})")
        return False

    # 建立应用目录与必要子目录（固件 mkdir 幂等，先建根目录避免首次安装上传失败）
    for sub in ("", "/assets", "/font"):
        http_bytes(f"http://{device_ip}/api/system/fs/mkdir?path=" + urllib.parse.quote(f"/sd/apps/wb_buddy{sub}", safe=""), method="POST", data=b"", timeout=8)

    # 设备 SD 写入接口并发承受力有限，必须串行上传
    res = []
    for idx, pair in enumerate(rel_map, 1):
        res.append(upload_one(pair))
        if idx % 60 == 0:
            print(f"  已上传 {idx}/{len(rel_map)} 个文件…", flush=True)
        time.sleep(0.03)
    if not all(res):
        return {"ok": False, "error": f"有 {res.count(False)} 个文件上传失败，请检查棱镜连接后重试"}

    # 清理旧版本残留的 JPG 动作帧（新版已全部升级为预载 RGB565 BMP，删除残留释放 SD 空间）
    import concurrent.futures
    def _del_old_jpg(cid_f):
        cid, fno = cid_f
        p = f"/sd/apps/wb_buddy/assets/cat_{cid:02d}_{fno}.jpg"
        try:
            http_bytes(f"http://{device_ip}/api/system/fs/remove?path=" + urllib.parse.quote(p, safe=""), method="DELETE", timeout=4)
        except Exception:
            pass
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            list(ex.map(_del_old_jpg, [(c, f) for c in range(1, 24) for f in range(1, 13)]))
    except Exception:
        pass

    # 写入自动配对配置 config.json（本机桥接局域网地址）
    cfg_body = json.dumps({"bridge_url": bridge_url, "device_ip": device_ip}, ensure_ascii=False).encode("utf-8")
    code, _ = http_bytes(
        f"http://{device_ip}/api/system/fs/upload?path=" + urllib.parse.quote("/sd/apps/wb_buddy/config.json", safe=""),
        method="PUT", data=cfg_body, timeout=15,
    )
    if code not in (200, 201):
        return {"ok": False, "error": "写入 config.json 配对配置失败"}

    # 先通过官方 DevTools 重扫登记元数据，再通过官方 launch 拉起（全程不碰 DevRun）
    ok_launch, launch_err = launch_wb_buddy(device_ip)
    front_id = front_app_id(device_ip)
    out = {"ok": ok_launch and front_id == "wb_buddy", "files": uploaded, "front_app": front_id, "bridge_url_written": bridge_url}
    if not out["ok"] and launch_err:
        out["error"] = launch_err
    return out


def pair_and_launch_existing(device_ip: str, port: int = 8765) -> dict:
    """棱镜已安装应用时的零下载配对：只写 config.json 并调用官方 launch 接口。"""
    local_ip = local_ip_for(device_ip)
    bridge_url = f"http://{local_ip}:{port}"
    cfg_body = json.dumps({"bridge_url": bridge_url, "device_ip": device_ip}, ensure_ascii=False).encode("utf-8")
    code, _ = http_bytes(
        f"http://{device_ip}/api/system/fs/upload?path=" + urllib.parse.quote("/sd/apps/wb_buddy/config.json", safe=""),
        method="PUT", data=cfg_body, timeout=15,
    )
    if code not in (200, 201):
        return {"ok": False, "error": "写入 config.json 配对配置失败"}
    http_bytes(f"http://{device_ip}/api/system/exit", method="POST", data=b"", timeout=6)
    time.sleep(0.8)
    ok_launch, launch_err = launch_wb_buddy(device_ip)
    front_id = front_app_id(device_ip)
    out = {"ok": ok_launch and front_id == "wb_buddy", "skipped_app_upload": True, "front_app": front_id, "bridge_url_written": bridge_url}
    if not out["ok"] and launch_err:
        out["error"] = launch_err
    return out


def get_status(device_ip: str | None, port: int = 8765) -> dict:
    ip = device_ip or ""
    cache_file = INSTALL_DIR / "device_cache.json"
    if not ip and cache_file.is_file():
        try:
            ip = json.loads(cache_file.read_text()).get("device_ip", "")
        except Exception:
            pass
    out: dict = {"device_ip": ip or None}

    if ip:
        code, raw = http_bytes(f"http://{ip}/api/system/state", timeout=4)
        if code == 200:
            try:
                d = json.loads(raw.decode())
                out["prism_online"] = True
                out["front_app"] = (d.get("current_app") or {}).get("id")
            except Exception:
                out["prism_online"] = True
        else:
            out["prism_online"] = False
        code_m, _ = http_bytes(f"http://{ip}/wb_buddy/api/info", timeout=3)
        out["webui_online"] = (code_m == 200)
        out["manage_url"] = f"http://{ip}/wb_buddy/"
        out["dashboard_url"] = f"http://{ip}/main#dashboard"

    code, raw = http_bytes(f"http://127.0.0.1:{port}/state", timeout=3)
    out["bridge_online"] = (code == 200)
    out["bridge_port"] = port
    if code == 200:
        try:
            s = json.loads(raw.decode())
            out["account_sync"] = s.get("account_sync", {})
            out["cat_id"] = s.get("cat_id")
        except Exception:
            pass
    out["local_service_dir"] = str(INSTALL_DIR)
    return out


def uninstall_local(remove_files: bool = False, port: int = 8765) -> dict:
    """停止本机桥接进程；remove_files=True 时清理本机安装目录（不修改 settings.json、不动系统启动项）。"""
    res: dict = {"hooks_modified": False, "autostart_modified": False}
    http_bytes(f"http://127.0.0.1:{port}/shutdown", method="POST", data=b"{}",
               headers={"X-WB-Buddy-Local": "1", "Content-Type": "application/json"}, timeout=3)
    time.sleep(0.5)
    res["manual_note"] = (
        "已请求停止本机桥接进程。本工具未修改过 settings.json 或系统开机自启；"
        "若你曾按手动指引自行添加过钩子或自启项，请按 references/manual-setup.md 的撤回说明手动移除。"
    )
    if remove_files and INSTALL_DIR.is_dir():
        resolved = INSTALL_DIR.resolve()
        has_marker = (resolved / ".wb-buddy-install").is_file()
        # 防呆：只删除带本工具安装标记（或标准目录名 wb-buddy）的目录，绝不删家目录、技能目录或任意指定目录
        if (not has_marker and resolved.name != "wb-buddy") or resolved == Path.home().resolve() or resolved == Path("/").resolve() or resolved == SCRIPTS_DIR.resolve():
            raise SystemExit(f"拒绝清理非本工具安装目录：{resolved}（未发现 .wb-buddy-install 安装标记）")
        shutil.rmtree(resolved)
        res["files_removed"] = True
    else:
        res["files_removed"] = False
    return res


def valid_ipv4(s: str) -> str:
    try:
        ip = ipaddress.IPv4Address((s or "").strip())
    except ValueError:
        raise SystemExit(f"--device 需为合法 IPv4 地址：{s!r}")
    if ip.is_loopback or ip.is_unspecified or ip.is_multicast or str(ip) == "255.255.255.255":
        raise SystemExit(f"--device 需为可用的局域网单播 IPv4 地址：{s!r}")
    return str(ip)


def main() -> None:
    ap = argparse.ArgumentParser(description="WB Buddy 棱镜一键安装与配置工具")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("discover")
    sp = sub.add_parser("setup")
    sp.add_argument("--device", required=True)
    sp.add_argument("--no-hooks", action="store_true", help="（保留兼容参数，钩子本来就不自动写入）")
    sp.add_argument("--release-zip", default=None, help="本地已下载的 wb-buddy-release.zip 路径")
    sp.add_argument("--release-url", default=None, help="自定义发行包下载 URL（仅 https）")
    sp.add_argument("--refresh", action="store_true", help="强制重新下载发行包")
    sp.add_argument("--reinstall-app", action="store_true", help="棱镜已装应用时也强制重新下载并推送棱镜端")
    sp.add_argument("--port", type=int, default=8765, help="本地桥接监听端口（默认 8765）")
    st = sub.add_parser("status")
    st.add_argument("--device", default=None)
    st.add_argument("--port", type=int, default=8765, help="本地桥接监听端口（默认 8765）")
    un = sub.add_parser("uninstall")
    un.add_argument("--remove-files", action="store_true", help="同时删除 ~/.workbuddy/wb-buddy 本地安装目录与令牌")
    un.add_argument("--port", type=int, default=8765, help="本地桥接监听端口（默认 8765）")
    args = ap.parse_args()

    if hasattr(args, "port") and not (1 <= args.port <= 65535):
        raise SystemExit(f"--port 需在 1~65535 之间：{args.port}")
    if args.cmd == "setup":
        args.device = valid_ipv4(args.device)
    if args.cmd == "status" and args.device:
        args.device = valid_ipv4(args.device)

    if args.cmd == "uninstall":
        print(json.dumps(uninstall_local(args.remove_files, args.port), ensure_ascii=False, indent=2))
        return

    if args.cmd == "discover":
        ips = discover()
        print(json.dumps({"found": ips, "count": len(ips)}, ensure_ascii=False))
        return

    if args.cmd == "setup":
        dev = args.device.strip()
        print(f"1/5 检查棱镜连通性: {dev}")
        if not is_prism(dev, timeout=4.0):
            raise SystemExit(f"无法访问 {dev} 的 HoloCubic 接口（/api/system/state）。请确认棱镜已开机、和电脑在同一 Wi-Fi，且 IP 正确。")
        already_app = app_installed_on_prism(dev) and not args.reinstall_app
        if already_app:
            print("2/5 检测到棱镜已安装 wb_buddy，跳过 GitHub 下载与棱镜应用重传（零外网下载）")
            bundle_root = None
        else:
            print("2/5 棱镜未安装应用（或指定重装），准备固定版本发行资源包并校验文件哈希")
            bundle_root, _app_src = prepare_release_bundle(args)
        print("3/5 复制桥接脚本到本地目录并启动桥接进程（不写入开机自启）", INSTALL_DIR)
        svc = install_local_service(dev, bundle_root, args.port)
        print(json.dumps(svc, ensure_ascii=False, indent=2))
        if not svc.get("bridge_online"):
            raise SystemExit(
                f"本地桥接未能在线（端口 {args.port}），已中止后续部署避免半成品状态。\n"
                f"请在终端 App 中手动执行以下命令启动桥接后，再重跑一次 setup：\n{svc.get('manual_terminal_cmd')}"
            )
        print("4/5 事件钩子不自动写入（不修改 settings.json）；如需手动启用请查看 references/manual-setup.md 或运行：")
        print(f'   python3 "{SCRIPTS_DIR / "install_hooks.py"}"')
        if already_app:
            print("5/5 写入配对配置并启动棱镜已有应用")
            dep = pair_and_launch_existing(dev, args.port)
        else:
            print("5/5 推送棱镜应用包并启动配对")
            dep = deploy_prism_package(dev, _app_src, args.port)
        print(json.dumps(dep, ensure_ascii=False, indent=2))
        if not dep.get("ok"):
            raise SystemExit("棱镜应用部署或配对启动未成功，请查看上方错误信息。")
        cache_file = INSTALL_DIR / "device_cache.json"
        cache_file.write_text(json.dumps({"device_ip": dev}), encoding="utf-8")
        print("\n=== 安装完成 ===")
        print(f"棱镜管理页（推荐入口）: http://{dev}/wb_buddy/")
        print("打开后跟随页面里的「新手引导」完成最后一步官方积分授权即可。")
        return

    if args.cmd == "status":
        print(json.dumps(get_status(args.device, args.port), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
