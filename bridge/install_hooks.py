#!/usr/bin/env python3
"""WB Buddy 事件钩子「手动配置指引」与只读状态检查（不修改任何配置文件）。

设计说明（遵循最小权限与安全审核要求）：
- 本脚本绝不写入、修改或删除 settings.json，也不自动备份或移动任何用户配置文件。
- 默认模式：打印清晰的手动配置步骤和 JSON 片段，由用户本人在知情后自行粘贴到配置文件。
- --status：只读读取 settings.json，检查指向本机桥接地址的钩子是否已存在并输出状态。
- --snippet：仅以标准输出打印可复制的钩子配置文本，供手动复制使用。

路径基准：配置路径为运行时用户家目录标准位置；脚本内部不写死工作区绝对路径。
"""
import argparse
import json
import os
from pathlib import Path

WB_CFG = Path(os.environ.get("WORKBUDDY_CONFIG_DIR") or (Path.home() / ".workbuddy"))
SETTINGS = WB_CFG / "settings.json"
HOOK_PATH = "/wb_buddy/hook"

EVENTS = [
    "UserPromptSubmit",
    "PreToolUse",
    "PostToolUse",
    "PostToolUseFailure",
    "Notification",
    "Stop",
    "SubagentStart",
    "SubagentStop",
    "PermissionRequest",
]


def status(port: int = 8765) -> dict:
    """只读检查配置文件中指向本机桥接的钩子条目数量，不做任何写入。"""
    target_url = f"http://127.0.0.1:{port}{HOOK_PATH}"
    legacy_url = f"http://127.0.0.1:{port}/hook"
    try:
        data = json.loads(SETTINGS.read_text(encoding="utf-8")) if SETTINGS.is_file() else {}
        hooks = data.get("hooks") if isinstance(data.get("hooks"), dict) else {}
        cnt = 0
        for _ev, arr in hooks.items():
            if not isinstance(arr, list):
                continue
            for item in arr:
                if not isinstance(item, dict):
                    continue
                for h in (item.get("hooks") or []):
                    if isinstance(h, dict) and h.get("type") == "http" and str(h.get("url", "")) in (target_url, legacy_url):
                        cnt += 1
        return {"ok": True, "installed": cnt >= 5, "hook_items": cnt, "settings_path": str(SETTINGS), "url": target_url}
    except Exception as e:
        return {"ok": False, "installed": False, "error": str(e), "settings_path": str(SETTINGS)}


def snippet_text(port: int = 8765) -> str:
    """生成供用户手动复制的 JSON 文本片段（只返回字符串，不触碰磁盘文件）。"""
    url = f"http://127.0.0.1:{port}{HOOK_PATH}"
    one = {"hooks": [{"type": "http", "url": url, "method": "POST", "timeout": 5}]}
    sample = {ev: [one] for ev in EVENTS}
    return json.dumps(sample, ensure_ascii=False, indent=2)


def guide_text(port: int = 8765) -> str:
    return (
        "【手动配置 WorkBuddy 实时事件钩子（可选）】\n"
        "本工具不会自动修改你的配置文件。事件钩子仅用于让棱镜显示更实时的工具事件文案；\n"
        "不配钩子也能正常显示模型、上下文 Token、三档积分和会话计数。\n\n"
        f"如需开启，请由你本人手动操作：\n"
        f"1. 确认本地桥接已启动（浏览器访问 http://127.0.0.1:{port}/state 能返回 JSON 即在线）。\n"
        f"2. 先手动备份文件：{SETTINGS}\n"
        f"3. 用文本编辑器打开该文件，在顶层 \"hooks\" 对象里，为下列 9 个事件各添加一项指向 "
        f"http://127.0.0.1:{port}{HOOK_PATH} 的 HTTP 钩子（保留你原有的其他钩子条目）：\n"
        f"   事件列表：{', '.join(EVENTS)}\n"
        f"4. 下方是格式化好的参考片段（请手动合并进已有的 hooks 对象，不要直接覆盖整份文件；合并时留意 JSON 逗号）：\n\n"
        + snippet_text(port)
        + "\n\n撤回方法：手动从 settings.json 的 hooks 中删除 url 为上述 /wb_buddy/hook 地址的条目并保存即可。\n"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="WB Buddy 事件钩子手动配置指引与只读状态检查（不修改配置文件）")
    parser.add_argument("--port", type=int, default=8765, help="本地桥接端口（默认 8765）")
    parser.add_argument("--status", action="store_true", help="只读检查当前钩子是否已配置并输出 JSON")
    parser.add_argument("--snippet", action="store_true", help="仅打印可供手动复制的 JSON 片段")
    args = parser.parse_args()
    if not (1 <= args.port <= 65535):
        raise SystemExit(f"--port 需在 1~65535 之间：{args.port}")
    if args.status:
        print(json.dumps(status(args.port), ensure_ascii=False, indent=2))
    elif args.snippet:
        print(snippet_text(args.port))
    else:
        print(guide_text(args.port))
