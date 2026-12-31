# 手动可选配置指引（事件钩子 / 开机自启）

> 本页全部内容都是**给用户本人阅读的手动操作步骤**。本技能不会、也不应替你自动修改 `~/.workbuddy/settings.json`，也不会自动创建系统开机自启项。
> AI 助手请只把这些说明和参考片段转述/展示给用户，由用户自己在文本编辑器或终端里完成；不要写脚本代用户执行写入。

## 一、手动启动本地桥接（无需配置任何自启）

桥接就是一个普通的本地 Python 进程，运行起来就能用：

- macOS / Linux（在「终端」App 中执行，关闭该窗口即停止）：
  ```bash
  python3 "$HOME/.workbuddy/wb-buddy/wb_bridge.py" --device <棱镜IP>
  ```
- Windows（在「终端 / PowerShell / 命令提示符」中执行）：
  ```bat
  python "%USERPROFILE%\.workbuddy\wb-buddy\wb_bridge.py" --device <棱镜IP>
  ```
- 检查桥接是否在线：浏览器访问 `http://127.0.0.1:8765/state`，能返回 JSON 即正常。
- 停止桥接：关闭对应终端窗口，或运行技能目录下的 `prism_cli.py uninstall`（该命令只调用本机回环 `/shutdown` 停止桥接进程）。

## 二、可选：手动添加 WorkBuddy 实时事件钩子

不配钩子也不影响模型、上下文 Token、三档积分和会话计数；配上钩子后，棱镜上的事件文案会随工具调用更即时地变化（如「正在施法·读文件」等）。桥接收到钩子请求后会立即返回 `{}` 放行，**不会拦截或改变任何工具执行结果**。

### 手动添加步骤
1. 确认桥接已在运行（浏览器打开 `http://127.0.0.1:8765/state`）。
2. 先手动备份配置文件：把 `~/.workbuddy/settings.json`（Windows：`%USERPROFILE%\.workbuddy\settings.json`）复制一份到桌面。
3. 获取参考片段（只读输出，不修改文件）：
   - 可查看本目录安装副本中的 `install_hooks.py`，用 `python3 ~/.workbuddy/wb-buddy/install_hooks.py --snippet` 打印；或直接用下面这段片段。
   - 参考片段中每个事件对应一个条目结构（示例为 `PreToolUse`，其余 8 个事件名替换键名即可）：
     ```json
     "PreToolUse": [
       { "hooks": [ { "type": "http", "url": "http://127.0.0.1:8765/wb_buddy/hook", "method": "POST", "timeout": 5 } ] }
     ]
     ```
4. 用文本编辑器打开 `settings.json`，找到顶层 `"hooks"` 对象（没有就新建一个），为以下 **9 个事件**各添加一个如上结构的数组元素（若该事件下已有你自己的其他钩子，请把新条目追加在后面，**不要覆盖或删除原有条目**，并注意相邻条目之间的英文逗号 `,`）：
   - `UserPromptSubmit`
   - `PreToolUse`
   - `PostToolUse`
   - `PostToolUseFailure`
   - `Notification`
   - `Stop`
   - `SubagentStart`
   - `SubagentStop`
   - `PermissionRequest`
5. 保存文件。WorkBuddy 会自动监听配置变更，无需重启应用。
6. 只读验证：浏览器访问 `http://127.0.0.1:8765/hooks/status`（或运行 `python3 ~/.workbuddy/wb-buddy/install_hooks.py --status`）能看到 `installed: true`。在管理页的「事件流与设备」页也能看到「已检测到手动配置的钩子」。

### 手动撤回钩子
用文本编辑器打开 `settings.json`，把上面 9 个事件里 `url` 指向 `http://127.0.0.1:8765/wb_buddy/hook` 的条目删掉（保留你自己的其他钩子），保存即可。

## 三、可选：手动设置开机自启

本技能不提供自动写自启的脚本。如果你希望开机自动启动桥接，请自行按下面方式创建（撤回时删除对应文件即可）：

### macOS（LaunchAgent）
1. 确认桥接脚本位置：`$HOME/.workbuddy/wb-buddy/wb_bridge.py`。
2. 在「文本编辑」中新建文件并保存为 `~/Library/LaunchAgents/com.wbbuddy.bridge.plist`，内容如下（把 `用户名` 替换为你的 Mac 用户名，例如 `/Users/ming`；`<棱镜IP>` 换成设备地址）：
   ```xml
   <?xml version="1.0" encoding="UTF-8"?>
   <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
   <plist version="1.0">
   <dict>
     <key>Label</key><string>com.wbbuddy.bridge</string>
     <key>ProgramArguments</key>
     <array>
       <string>/usr/bin/python3</string>
       <string>/Users/用户名/.workbuddy/wb-buddy/wb_bridge.py</string>
       <string>--device</string>
       <string>&lt;棱镜IP&gt;</string>
     </array>
     <key>RunAtLoad</key><true/>
     <key>KeepAlive</key><true/>
   </dict>
   </plist>
   ```
3. 在你自己的「终端」App 里手动执行（一次即可）：
   `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.wbbuddy.bridge.plist`
4. **手动撤回**：在「终端」执行 `launchctl bootout gui/$(id -u)/com.wbbuddy.bridge`，然后把 `~/Library/LaunchAgents/com.wbbuddy.bridge.plist` 拖进废纸篓。

### Windows（启动文件夹快捷方式）
1. 按 `Win + R`，输入 `shell:startup` 回车，打开当前用户的「启动」文件夹。
2. 在该文件夹空白处右键 →「新建」→「快捷方式」：
   - 对象位置填写（把 `<你的用户名>` 和 `<棱镜IP>` 替换为真实值）：
     `"C:\Users\<你的用户名>\AppData\Local\Programs\Python\Python312\pythonw.exe" "C:\Users\<你的用户名>\.workbuddy\wb-buddy\wb_bridge.py" --device <棱镜IP>`
   - 如果找不到 `pythonw.exe` 的实际路径，可在命令提示符里运行 `where pythonw` 查询后再填；填 `pythonw.exe` 或完整 Python 安装路径均可。
   - 名称填 `WB Buddy Bridge`。
3. **手动撤回**：再次按 `Win + R` 输入 `shell:startup`，把 `WB Buddy Bridge` 快捷方式删除即可（当前已运行的进程可在任务管理器中结束 pythonw.exe）。
