---
name: prism-buddy
display_name: 分光棱镜搭档
display_name_en: HoloCubic Prism Partner
description: 分光棱镜（HoloCubic）与 WorkBuddy桌宠（WB Buddy）应用的一键安装、本地服务配置、配对排障与卸载指南。当用户提到分光棱镜、HoloCubic、分光棱镜搭档、棱镜全息宠物、安装棱镜应用、WB Buddy、WorkBuddy桌宠、棱镜桌宠、棱镜连不上、棱镜离线、配置棱镜积分显示或卸载棱镜桌宠本地服务时使用。第三方开源工具（非 WorkBuddy 官方出品），技能与配套应用免费。
description_zh: 把 WB Buddy 全息喵装进分光棱镜（HoloCubic），自动部署棱镜应用并配置本地 Python 桥接完成配对；事件钩子与开机自启仅提供手动指引，由用户自行决定是否配置。
description_en: Set up the WB Buddy holographic companion on HoloCubic prism devices with local Python bridge pairing. Event hooks and login auto-start are optional and configured manually by the user.
version: 1.0.2
author: MiHack
agent_created: true
examples_zh:
  - "帮我把分光棱镜全息搭子装好并运行起来"
  - "我有一台 HoloCubic，帮我安装 WB Buddy 并配置本地服务"
  - "我的棱镜 WB Buddy 连不上积分了，帮我检查一下"
examples_en:
  - "Install the WB Buddy holographic companion on my HoloCubic prism"
  - "Set up the local bridge service for my prism display"
  - "My prism app is offline, help me diagnose and fix it"
---

# 分光棱镜（HoloCubic）WB Buddy 一键安装与配置助手

## 目标与原理

WorkBuddy桌宠（WB Buddy）由两部分组成，缺一不可（仅换肤动画和投喂互动可独立运行）：

1. **棱镜端 Lua 应用**：部署在设备 SD 卡 `/sd/apps/wb_buddy/`，自带管理网页（`http://<棱镜IP>/wb_buddy/`）、全部原生动作帧与主题掉落素材，可直接由设备本地提供换肤、投喂互动和抓快照功能。
2. **电脑端本地桥接服务**：运行在用户自己的 Mac / Windows 电脑上（纯 Python 标准库，无需 pip 依赖），负责读取本机 WorkBuddy 会话/模型/上下文 Token、通过官方 OAuth 自动同步三档积分，并在用户手动配置后可选接收 WorkBuddy 实时事件钩子。

## 服务边界、权限与使用前说明（执行安装前必须遵守）

1. **身份与费用**：本技能是第三方社区开源工具，非 WorkBuddy 官方出品，不提供官方认证背书；技能、桥接与棱镜应用完全免费，无内购或订阅。运行对话本身消耗的 WorkBuddy 模型积分属用户日常模型使用；同步显示的三档积分是用户自有 WorkBuddy 账号的套餐/额外/总积分查询。角色形象来自 WorkBuddy 公开图鉴，权利归原权利人所有，仅作个人桌面伴侣展示。
2. **外部下载与供应链安全**：优先零下载——若棱镜已通过 Cubic 社区商店或其他方式装好 `wb_buddy`，`setup` 直接复用设备已有应用，只配置电脑桥接与配对，不访问 GitHub。仅当棱镜未安装应用时，才从开发者 GitHub 仓库 `https://github.com/MiDark/holocubic-wb-buddy` 固定版本 `v1.0.0` Releases 下载 `wb-buddy-release.zip`（约 5.6MB，缓存于 `~/.workbuddy/wb-buddy/cache/`），并逐项校验解压后棱镜文件树的 SHA-256 与本技能内置哈希一致后才部署。下载只使用系统代理设置，不内置第三方镜像站。电脑端执行的 Python 脚本全部来自本技能包 `scripts/`，绝不执行下载包中的脚本。
3. **权限与修改范围（必须先向用户明确说明以下事项并取得用户明确同意后，才能执行 `setup`；未同意前只做 discover/status 等只读检查）**：
   - 写入 `~/.workbuddy/wb-buddy/`（桥接脚本、素材、日志与缓存），并在本机 `8765` 端口把 `wb_bridge.py` 作为**普通本地后台进程**启动一次（棱镜通过局域网访问；不写开机自启，电脑重启后需重新运行 setup 或按提示手动启动）。
   - **绝不自动修改的配置**：本技能（包括 `prism_cli.py`、`install_hooks.py`、`install_service.py` 和本地桥接服务）**不会自动写入或修改 `~/.workbuddy/settings.json`，也不会自动创建 LaunchAgent 或 Windows 启动文件夹项**。事件钩子和开机自启属于可选增强，只提供文字指引和参考片段，由用户本人在知情后**自行手动配置**（详见 `@references/manual-setup.md`）。你（AI 助手）也不要代用户自动写入这些系统配置——请把步骤和片段交给用户手动粘贴或放置。
   - 数据读取：桥接以 SQLite 只读事务（`mode=ro` + `PRAGMA query_only`）查询本机 `~/.workbuddy/workbuddy.db` 获取模型、上下文长度、会话状态与计数；读取 `~/.workbuddy/tasks/<会话ID>/*.json` 中的任务标题与完成状态，以及 `~/.workbuddy/audit-log/<日期>.jsonl` 尾部记录中的工具名称（用于判断工作动态）；**不读取聊天原文、不扫描浏览器 HTTP 缓存**。桥接对 `settings.json` 仅做只读状态检查（检查是否有已存在的指向本机桥接的钩子）。
   - 数据流向与保存：OAuth 令牌保存在用户本机 `~/.workbuddy/wb-buddy/runtime/oauth_auth.json`（权限 0600）并仅用于请求 WorkBuddy 官方接口；积分/会话数据只在本机与局域网棱镜之间传输；天气数据请求公开 Open-Meteo 接口（读取棱镜 `settings.json` 的城市设置并发送城市名称或经纬度坐标）。桥接监听局域网 `8765` 端口供棱镜拉取状态，带 Host/Origin 校验且 OAuth 授权等敏感接口仅限可信来源（本机/棱镜）调用，请在可信家庭/办公 Wi-Fi 使用。不向开发者上传任何会话、令牌或遥测数据。
4. **撤回与卸载方式**：运行 `python3 "<技能目录>/scripts/prism_cli.py" uninstall` 会停止本机桥接进程（加 `--remove-files` 可进一步删除 `~/.workbuddy/wb-buddy/` 安装目录与登录令牌，执行删除前须向用户说明后果）。由于技能不写入 `settings.json` 和系统自启目录，卸载也**不会自动改动**这两个位置；若用户曾自行按手动指引添加过钩子或自启项，指引用户在 `@references/manual-setup.md` 中查看对应的手动删除方法。棱镜端在应用商店或启动器卸载应用即可。
5. **外部唤起与反馈**：管理页链接优先直接发给用户点击；如需用系统浏览器帮用户打开，先征得用户同意。使用反馈与问题报告渠道：GitHub Issues `https://github.com/MiDark/holocubic-wb-buddy/issues`（或通过 WorkBuddy 开放平台反馈渠道）。

## 执行流程（自动优先，卡壳再问用户）

### 1. 确认棱镜局域网 IP

- 若用户已给出 IP 或本机之前保存过（脚本会自动读取缓存），直接使用。
- 否则运行自动发现脚本（用 Bash 工具执行，路径请使用当前技能目录下的实际绝对路径，例如 `python3 "<技能目录>/scripts/prism_cli.py" discover`；Windows 用 `python`）：

  `python3 "<技能目录>/scripts/prism_cli.py" discover`（Windows 用 `python`）

- 若自动发现找到唯一一台设备，直接使用该 IP；若找到多台，列给用户挑选；若未找到，礼貌询问用户的棱镜 IP（提示：可在棱镜 Wi-Fi 设置界面或路由器后台查看，且棱镜必须与电脑连接同一个 Wi-Fi 网络，手机热点隔离会导致找不到）。

### 2. 一键完成安装与部署

执行前先按上文「权限与修改范围」向用户说明影响并取得明确同意；若用户尚未安装棱镜端应用，说明商店安装应用（推荐、零 GitHub 下载）或让技能代推（未装时首次拉取约 5.6MB 发行包）两种方式供用户选择。

然后执行：

`python3 "<技能目录>/scripts/prism_cli.py" setup --device <棱镜IP>`

关于棱镜应用与资源包获取（本技能包只含文本与脚本）：
- **棱镜已装 `wb_buddy`**（如通过 Cubic 社区商店一键安装）：自动走零下载路径，跳过 GitHub 与 SD 卡重传，只安装电脑桥接、配对并启动。若用户主动要求重推棱镜包可加 `--reinstall-app`。
- **棱镜未装应用**：脚本自动从固定版本 `v1.0.0` GitHub Releases 下载 `wb-buddy-release.zip` 到缓存并校验 SHA-256（走系统代理，局域网直连）。用户网络无法访问 GitHub 时，给用户两个清晰选择：① 优先在棱镜商店「社区应用」里一键安装 WorkBuddy桌宠后重新运行技能（推荐，零 GitHub）；② 用浏览器/下载器手动下载 `https://github.com/MiDark/holocubic-wb-buddy/releases/download/v1.0.0/wb-buddy-release.zip` 后执行 `python3 "<技能目录>/scripts/prism_cli.py" setup --device <棱镜IP> --release-zip "<下载的zip完整路径>"`。

脚本会自动完成：
- 把本技能包 `scripts/` 内的跨平台桥接脚本复制到独立目录 `~/.workbuddy/wb-buddy/`（只运行技能自带脚本，不执行下载包里的 Python 代码），缩略图等图片素材优先取自校验过的发行包（零下载路径则回退从棱镜读取）。
- 直接把本地桥接（`wb_bridge.py`，端口 8765）作为普通本地后台进程启动一次（**不注册系统开机自启**，电脑重启后可再运行一次 setup 或在终端手动执行脚本返回的 `manual_terminal_cmd` 启动）。
- 事件钩子**不做自动安装**：终端输出中会提示手动配置指引路径，需要时由用户本人阅读 `@references/manual-setup.md` 或运行只读的 `install_hooks.py`（仅打印文本、不改配置）获取 JSON 片段后自行粘贴。
- 棱镜未装应用（或指定 `--reinstall-app`）时向 SD 卡上传完整应用包；棱镜已装应用时只写入本机桥接地址 `config.json` 实现自动配对，再通过官方 DevTools `apps/rescan` 与官方 `launch` 拉起（不覆盖 DevRun 文件）。

### 3. 体检并帮用户打开管理页

执行体检命令确认各项状态：

`python3 "<技能目录>/scripts/prism_cli.py" status`

把管理页链接 `http://<棱镜IP>/wb_buddy/` 发给用户点击；如需帮用户用系统默认浏览器打开，先征得用户同意后再执行（macOS `open`、Windows `start`）。

### 4. 引导完成最后一步（积分授权）

简洁告知用户：
- 棱镜上已经能看到猫耳 Buddy 动态和模型/上下文状态了，网页端有「新手引导」向导（首次自动弹出，也可点右上角「新手引导」按钮）。
- 如果需要同步**三档积分和账单消耗曲线**，在管理页第 3 步或「积分与趋势」页点击「**浏览器授权登录**」，在打开的 WorkBuddy 官方页面确认一次即可，之后自动同步。
- 在「外观与布局」可开关「跟随 WorkBuddy 当前装备形象」（该项依赖官方 OAuth 授权，完成下方积分授权登录后生效），在「Buddy 图鉴」可换 23 款职业喵（鼠标悬停可预览动作）；轻敲棱镜顶部触发按职业随机的主题掉落，前后/左右往复晃动可切换布局与形象。

### 5. 用户要求卸载本机服务时

先向用户说明将停止本机桥接进程（棱镜端动画仍可独立展示，但不再更新模型/积分等电脑数据；不会自动改动 settings.json 或系统自启项），确认后执行：

`python3 "<技能目录>/scripts/prism_cli.py" uninstall`（Windows 用 `python`）

若用户明确要求连本地缓存、日志和 OAuth 登录令牌一并删除，再加 `--remove-files` 参数。棱镜上的应用可在棱镜商店/启动器卸载。若用户之前按手动指引自己加过开机自启或事件钩子，把 `@references/manual-setup.md` 中对应的「手动撤回」小节发给用户请其自行删除。

## 可选增强：手动事件钩子与手动开机自启

默认安装只包含本地桥接进程与棱镜配对（已能正常显示模型、上下文、会话、三档积分，换喵/布局/投喂也可用）。用户主动询问「怎么加实时事件钩子」「怎么设置开机自启」时，读取 `@references/manual-setup.md`，把其中的**手动操作步骤**讲给用户请其本人完成；不要代用户写入 `settings.json` 或系统自启目录。

## 故障排查

遇到「找不到设备 / 上传超时 / 网页连不上桥接 / 积分显示 `--` / 防火墙拦截 / 技能搜索与专家区别」等问题时，读取 `@references/troubleshooting.md` 按对应章节处理，不要盲目重装或修改 WorkBuddy 全局设置。
