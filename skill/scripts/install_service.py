#!/usr/bin/env python3
"""WB Buddy 本地桥接「手动运行指引与状态检查」工具（支持 macOS / Windows，Python 3.9+）。

设计说明（遵循最小权限与安全审核要求）：
- 本脚本不写入系统开机自启目录。
- 默认打印手动启动桥接与可选自启的指引文本，由用户本人在知情后决定如何配置。
- --run：在当前终端前台运行桥接（os.execv 替换为桥接进程，关闭该终端即停止），不产生任何持久化启动项。
- --status：只读请求本机回环桥接接口检查是否在线。

用法（路径基准：自动通过 __file__ 定位脚本所在目录）：
  python3 install_service.py --device 192.168.1.77              # 查看手动运行与自启指引
  python3 install_service.py --run --device 192.168.1.77        # 在当前终端前台启动桥接
  python3 install_service.py --status --port 8765               # 只读检查桥接状态
"""
from __future__ import annotations

import argparse
import ipaddress
import json
import os
import sys
import urllib.request
from pathlib import Path

DIRECT_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
SCRIPT_DIR = Path(__file__).resolve().parent
BRIDGE_SCRIPT = SCRIPT_DIR / "wb_bridge.py"


def clean_child_env() -> dict:
    """剥离 AI 沙箱工具注入的 broker 环境变量，供需要干净子进程环境的调用方复用。"""
    env = dict(os.environ)
    for k in list(env.keys()):
        ku = k.upper()
        if ku in ("PYTHONPATH", "PYTHONHOME", "PYTHONSTARTUP", "SANDBOX_CENTER_IPC_ADDRESS", "TOYBOX_SANDBOX_SOCK"):
            env.pop(k, None)
        elif ku.startswith(("CODEBUDDY_SANDBOX_", "CODEBUDDY_BROKERED_", "SANDBOX_IPC_")):
            env.pop(k, None)
    return env


def status(port: int = 8765) -> dict:
    try:
        with DIRECT_OPENER.open(f"http://127.0.0.1:{port}/state", timeout=3) as r:
            d = json.loads(r.read().decode("utf-8"))
        return {"ok": True, "online": True, "device_host": d.get("device_host"), "port": port}
    except Exception as e:
        return {"ok": True, "online": False, "error": str(e), "port": port}


def guide_text(device: str, port: int) -> str:
    py = "python" if os.name == "nt" else "python3"
    run_cmd = f'{py} "{BRIDGE_SCRIPT}" --device {device} --port {port}'
    return (
        "【本地桥接手动运行指引】\n"
        "本脚本不会写入系统开机自启项。桥接是一个普通 Python 进程，由你手动启动后即可工作。\n\n"
        f"1. 立即使桥接生效：\n"
        f"   - 方式 A：在当前终端前台运行（关闭该终端窗口即停止）：\n     {run_cmd}\n"
        f"   - 方式 B：在本工具所在目录后台启动一次（关机或手动结束后失效）：\n"
        f"     重新运行技能的 setup 命令即可自动拉起这个本地桥接进程（不会写自启注册表/文件夹）。\n"
        f"2. 如确实需要开机自启（完全可选，请自行创建启动项，本技能不代写）：\n"
        f"   - macOS：具体的手动 plist 模板与加载命令，请查阅技能包内 references/manual-setup.md 的 macOS 小节，由你本人手动创建并加载。\n"
        f"   - Windows：具体的手动启动项快捷方式创建方法，请查阅技能包内 references/manual-setup.md 的 Windows 小节。\n"
        f"3. 卸载撤回：关闭运行桥接的终端窗口或结束对应 python/pythonw 进程即可；若你之前手动创建过上述自启项，请自行删除对应文件。\n"
    )


def main() -> None:
    ap = argparse.ArgumentParser(description="WB Buddy 桥接手动运行指引与状态检查（不写系统自启）")
    ap.add_argument("--device", default="192.168.1.77", help="棱镜局域网 IPv4 地址")
    ap.add_argument("--port", type=int, default=8765, help="桥接监听端口（默认 8765）")
    ap.add_argument("--run", action="store_true", help="在当前终端前台运行桥接（不写任何自启配置）")
    ap.add_argument("--status", action="store_true", help="只读检查桥接在线状态并输出 JSON")
    args = ap.parse_args()
    if not (1 <= args.port <= 65535):
        raise SystemExit(f"--port 需在 1~65535 之间：{args.port}")
    if args.status:
        print(json.dumps(status(args.port), ensure_ascii=False, indent=2))
        return
    try:
        ip = ipaddress.IPv4Address(args.device.strip())
        if ip.is_loopback or ip.is_unspecified or ip.is_multicast:
            raise ValueError
        device = str(ip)
    except ValueError:
        raise SystemExit(f"请提供合法的棱镜局域网 IPv4 地址：{args.device!r}")
    if args.run:
        if not BRIDGE_SCRIPT.is_file():
            raise SystemExit(f"未找到桥接脚本：{BRIDGE_SCRIPT}（请先运行技能的 setup 安装到本机目录）")
        os.execv(sys.executable, [sys.executable, str(BRIDGE_SCRIPT), "--device", device, "--port", str(args.port)])
    print(guide_text(device, args.port))


if __name__ == "__main__":
    main()
