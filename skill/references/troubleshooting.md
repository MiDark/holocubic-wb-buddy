# 分光棱镜 WB Buddy 常见故障排查手册

## 1. 自动发现找不到棱镜（discover 返回空）
- 原因 A：棱镜和电脑不在同一个局域网（例如电脑开了热点、棱镜连家里 Wi-Fi，或路由器开启了 AP 客户端隔离）。
- 原因 B：电脑开了代理/VPN 且代理劫持了局域网请求。`prism_cli.py` 内置了禁用代理直连 opener，一般不受代理影响；若仍失败，请用户暂时关闭代理/VPN 后重试。
- 处理：请用户告知棱镜 IP（在棱镜系统设置的网络信息里查看），然后用 `setup --device <IP>` 直接指定部署（脚本会先测试该 IP 的 `/api/system/state` 可达性并给出明确报错）。

## 2. 棱镜前台运行的是别的应用，安装后没切换过去
- `setup` 在需要上传应用包时先调用 `/api/system/exit` 退回桌面释放 SD 卡带宽，随后统一调用官方 `POST /devtools/api/apps/rescan` 重扫应用列表，再调用官方 `POST /api/system/launch?id=wb_buddy` 拉起（全程不调用 `/code/run`，不修改 `/sd/apps/devrun/main.lua`，也不依赖应用内刷新指令）。
- 若设备未运行官方 DevTools 服务导致接口 404、应用列表仍停留在启动器：在棱镜启动器短按 `DOWN` 重扫应用列表，然后直接打开 WorkBuddy桌宠即可；也可重新运行一次 `setup --device <棱镜IP>`（若棱镜已完整安装会走零下载配对路径）。

## 3. 电脑重启后棱镜提示「桥接未连接」/ 用户想要开机自启
- 原因：本技能出于最小权限原则**不自动写入系统开机自启**（不写 LaunchAgents 或 Startup 文件夹），`setup` 启动的是普通本地后台桥接进程，电脑重启后需要重新拉起一次。
- 处理：最简单的方式是让用户重新对技能说一次「启动分光棱镜本地桥接」（或直接再运行一次 `setup --device <棱镜IP>`，已装应用会走零下载配对并启动桥接）。
- 若用户明确要求配置永久开机自启：读取 `@references/manual-setup.md` 的手动开机自启小节，把步骤交给**用户本人在 macOS「终端 (Terminal)」App 或 Windows `shell:startup` 中手动完成**，不要由 AI 代写自启文件。

## 4. Windows 防火墙导致棱镜访问不到电脑
- 表现：电脑上访问 `http://127.0.0.1:8765/state` 正常，但棱镜页面显示「桥接未连接」，配对测试也超时。
- 处理：让用户检查 Windows 安全中心弹窗，确保「专用网络」已勾选允许 `python.exe` / `pythonw.exe` 通信。也可在管理员 PowerShell 执行放行命令（需告知用户后由用户决定）：
  `New-NetFirewallRule -DisplayName "WB Buddy Bridge" -Direction Inbound -Protocol TCP -LocalPort 8765 -Action Allow -Profile Private`

## 5. 积分显示 `--` 或不同步
- 三档积分需要 WorkBuddy 官方 OAuth 令牌。引导用户打开管理页（`http://<棱镜IP>/wb_buddy/`）→「积分与趋势」→ 点击「浏览器授权登录」→ 在官方页面确认账号。
- 桥接会自动把令牌保存在 `~/.workbuddy/wb-buddy/runtime/oauth_auth.json`（权限 0600）并自动续期，每 1~2 分钟拉取一次账单。
- 若长期未同步，可在网页点「立即同步一次」或执行 `curl -X POST http://127.0.0.1:8765/credits_sync_now` 查看具体报错原因。

## 6. 图鉴手动换肤后又变回官方形象
- 默认开启了「跟随 WorkBuddy 当前装备形象」（`follow_wb_cat`），会跟随用户在 WorkBuddy 图鉴里选择的官方装扮。
- 若用户希望固定用某一只喵：在网页「Buddy 图鉴」手动点选一次会自动关闭跟随；或到「外观与布局 → 跟随 WorkBuddy 当前装备形象」关闭该开关。

## 7. 技能（Skill）与专家（Expert）的区别（用户问起时说明）
- **技能（Skill）**：流程与工具脚本包（如本「分光棱镜搭档」），负责安装、部署、排障等确定性操作，可在对话中通过关键词自动触发或手动调用。
- **专家（Expert）**：带有特定人设与专业知识的对话搭档，适合长期角色化交流。安装和运维棱镜应用用「分光棱镜搭档」技能最精准。
