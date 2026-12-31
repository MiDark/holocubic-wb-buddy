# WorkBuddy桌宠 · WB Buddy（HoloCubic 分光棱镜）

把 WorkBuddy 官方图鉴里的猫耳 Buddy，养进你的分光棱镜（HoloCubic）。支持 **23 款官方动态职业喵**、自动跟随你在 WorkBuddy 中选择的装备形象、实时模型与上下文 Token 显示、三档积分进度与消耗曲线、随喵人设的工作动态，以及按 23 喵职业定制的主题掉落互动（金币、元宝、红包、魔晶、烟花等 20 种表现）。

作者：**MiHack** · 已在 HoloCubic 固件 **1.221**（320×240）实机验证。

![WB Buddy 棱镜实拍](docs/banner.jpg)

## 推荐安装方式：在 WorkBuddy 里用「分光棱镜搭档」技能（免敲命令）

### 第 1 步：安装技能（无需技能上架市场，三选一）

1. **一键唤起 WorkBuddy 远程安装**：打开详情页点击「在 WorkBuddy 中一键安装技能」，或把下面这行链接完整粘贴到 **浏览器地址栏**回车（GitHub 会过滤 `workbuddy://` 超链接，请用复制粘贴方式打开），在 WorkBuddy 弹出的确认框中点击「安装」：
   ```text
   workbuddy://codebuddy-ide/skill/install?skillname=prism-buddy&downloadurl=https%3A%2F%2Fgithub.com%2FMiDark%2Fholocubic-wb-buddy%2Freleases%2Fdownload%2Fv1.0.0%2Fprism-buddy.zip&channelType=url
   ```
2. **粘贴安装口令给 WorkBuddy**：在任意 WorkBuddy 对话里直接发送下面这句，由 WorkBuddy 自动下载并安装到用户技能目录：
   > 请从 https://github.com/MiDark/holocubic-wb-buddy/releases/download/v1.0.0/prism-buddy.zip 下载技能包 zip（同名技能已存在请确认覆盖），解压后将包含 SKILL.md 的 prism-buddy 文件夹完整安装到用户级技能目录（macOS/Linux 为 ~/.workbuddy/skills/prism-buddy，Windows 为 %USERPROFILE%\.workbuddy\skills\prism-buddy），确认「分光棱镜搭档」技能已启用。
3. **手动导入 zip**：在右侧 **Releases** 下载 `prism-buddy.zip`，打开 WorkBuddy「**专家·技能·连接器 → 技能**」，点右上角「**添加技能 → 上传技能**」选择该 zip 导入。（技能上架市场后也可直接搜「分光棱镜」点「+」。）

### 第 2 步：让技能自动安装棱镜应用与本地服务

技能安装好后，在任意 WorkBuddy 对话里直接说：

> **帮我把分光棱镜 WB Buddy 装好并运行起来**

技能会自动搜索局域网内的棱镜 IP，完成本地桥接服务与开机自启安装、事件钩子安装、棱镜端应用推送与自动配对，并为你打开管理页。最后跟随页面里的「新手引导」完成一次官方授权登录即可同步三档积分。

## 方式二：手动下载安装包（Mac / Windows）

前往本仓库 **Releases** 下载最新版 `wb-buddy-release.zip` 并解压（压缩包内同时附带 `prism-buddy.zip` 技能包）：

- **macOS**：右键打开解压目录里的 `Mac安装本地服务.command`，按提示输入棱镜 IP；若系统询问是否允许 Python 接受传入网络连接，点「允许」。
- **Windows**：安装 Python 3.9+（勾选 Add to PATH）后，双击 `Windows安装本地服务.bat` 输入棱镜 IP；首次运行 Windows 防火墙弹窗请勾选「**专用网络**」允许。

> 手动安装包方式安装完成后，请保留整个解压目录不要移动或删除：开机自启服务从该目录内的 `bridge/` 启动。

### 打开管理页与授权

在浏览器访问 `http://<棱镜IP>/wb_buddy/`（或在设备管理主页点击本应用的「应用页面」）：
- 跟随自动弹出的 **新手引导** 完成连接检查、事件钩子与官方 OAuth 授权登录。
- 未配对电脑时也可使用换肤、动画展示、主题掉落互动等本地功能；配对后即可显示模型、上下文、积分和实时工作动态。「跟随 WorkBuddy 当前装备形象」依赖官方 OAuth 授权，在管理页完成积分授权登录后生效。

## 仓库目录说明

本仓库**根目录即为棱镜安装包**（符合 Cubic Store 官方应用结构规范）：

- `app.info`、`main.lua`、`main.png`、`info.html`、`web.html`、`font/`、`assets/`：棱镜 SD 卡 `/sd/apps/wb_buddy/` 所需全部文件（`app.info` 已声明 `allow_webui = true`）。
- `info.html`：支持简中 / 繁體 / English / 日本語切换（自动识别商店 `lang` 参数与系统语言），右上角附 GitHub 加星与技能远程一键安装入口。
- `bridge/`：运行在 Mac / Windows 上的本地桥接服务源码（纯 Python 标准库，无第三方依赖）。
- `skill/`：配套 WorkBuddy 技能「分光棱镜搭档」的完整源码（与 Releases 中的 `prism-buddy.zip` 一致，可审计）。棱镜已安装应用时技能全程零 GitHub 下载即可完成配对。
- `安装与使用指南.md`：离线随包的用户使用手册。

## 操作速查

- **实体按键**：HOME 退出 · UP 切四种界面 · LEFT / RIGHT 换肤 · DOWN 随机单品种掉落。
- **蓝牙手柄**（hidpad）：SELECT 或 HOME 退出 · START 切界面 · 左右换肤 · A / B 投喂。
- **体感**：轻敲顶部触发随机单品种掉落（20 种表现，一次只掉一种不混杂）；前后往复晃动换布局、左右往复晃动换喵。
- **状态与掉落**：左上角显示「喵名：人设状态词」（如咒语喵工作中显示「施法中」、摸鱼喵休息时显示「摸鱼中」），右侧运行/待查看数字居中。
- **性能与监控**：角色帧全部预转为 RGB565 BMP 内存句柄绘制（零 JPG 解码），按官方原版 APNG 总时长逐喵对齐原速播放；支持手柄边沿轮询与 HOME 安全退出清理；管理台「外观布局」内置实时性能监控卡。

## 隐私与安全说明

- 本地桥接以 SQLite 只读事务读取模型、上下文和会话计数（不读取聊天原文），OAuth 令牌只保存在你自己电脑（权限 `0600`），不向任何开发者服务器上传数据。
- 桥接接口启用 Host/Origin 白名单与回环钩子校验；棱镜端管理页的切布局、换喵、配对保存等写操作需要页面内一次性随机令牌，外部网页无法跨站伪造。
- 卸载电脑端服务与钩子：对「分光棱镜搭档」技能说「卸载本地服务」，或执行 `python3 "<技能目录>/scripts/prism_cli.py" uninstall`（加 `--remove-files` 同时清理本机安装目录与令牌）。

## 许可与权利说明

- 本仓库代码与脚本按 **MIT License** 开源；中文字库基于思源黑体（Noto Sans CJK，遵循 SIL Open Font License，许可见 `font/OFL-NotoSansCJK.txt`）。
- 内置图鉴猫形象素材来源于 WorkBuddy 官方公开图鉴资源，相关形象权利归 WorkBuddy 所有，仅用于个人桌面伴侣展示。
