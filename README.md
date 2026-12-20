# 多agent通知极简版

<p align="center">
  <img src="docs/agent-sleigh.jpg" width="540" alt="圣诞老人驾着雪橇，三只机械驯鹿从左到右分别代表 agy、Claude Code 和 Codex">
</p>

在 Mac 屏幕顶部查看 agy、Claude Code 和 Codex 的工作状态。任务完成、出错或需要回答时，灵动岛会展开提醒。点击「去确认」可回到原应用查看并决定。

> **源码来源**　本项目基于 **Mustafa Halabi 和 Mohammad Hammoud** 的 [Agents Island（mustafahalabi/agents-island）](https://github.com/mustafahalabi/agents-island) 源码二次开发。上游采用 [MIT 许可证](Resources/AgentsIsland-LICENSE.txt)。本仓库由 [DXiaoMeng](https://github.com/DXiaoMeng) 独立维护。

[下载 macOS 安装包](https://github.com/DXiaoMeng/multi-agent-notify-lite/releases/latest) · [改动与署名](#改动与署名) · [本地读取范围](#本地读取范围) · [自行构建](#本地构建与验证)

![露露在灵动岛中眨眼并左右轻摆](Previews/lulu-motion.gif)

## 安装

适用于 **macOS 14 及以上**，同一个 DMG 支持 Apple 芯片和 Intel。应用在访达中显示为 **Agent Island**，运行后位于屏幕顶部和菜单栏，不占用 Dock。

1. 从 [Releases](https://github.com/DXiaoMeng/multi-agent-notify-lite/releases) 下载以 `.dmg` 结尾的文件。若已安装旧版，请先从菜单栏退出。
2. 打开 DMG，将 Agent Island 拖到 Applications，推出磁盘映像，再从「应用程序」启动。
3. 点菜单栏里的胶囊图标，选择「预览完成提醒」测试。运行任一支持的工具后，灵动岛会自动检测该工具的本地会话记录。

应用使用本地临时签名，未经 Apple 公证。首次打开前请核对下载来源，并参阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)。受管理的设备请按所在组织的要求联系 IT 核准。

## 改动与署名

| 模块 | 源码来源与本版改动 |
| --- | --- |
| 顶部面板 | 基于 Agents Island 的 `NotchShape`、`NotchPanel` 和 `IslandView` 改写，提供横向拖动、位置记忆、边缘展开和普通屏幕的悬浮胶囊。 |
| 会话状态 | 参考并改写上游 `ClaudeSessions`、`CodexSessions` 的会话定位与事件解析。本版读取 Antigravity CLI 的本地 SQLite 数据库，聚合三种工具的运行和等待数量。 |
| 确认提醒 | 本版将待确认项排队，提供「去确认」和「5 分钟后提醒」。实际决定在原应用中完成，灵动岛不会代替用户授权。 |
| 视觉与动效 | 使用小鹿露露的像素头像，配合眨眼、左右摇头和同步工作波形。工具图标来自 [Lobe Icons](https://github.com/lobehub/lobe-icons)。 |

[完整署名与素材说明](Resources/NOTICE.txt) · [Agents Island 原始许可证](Resources/AgentsIsland-LICENSE.txt) · [Lobe Icons 原始许可证](Resources/LobeHub-LICENSE.txt)

| 工作状态 | 待确认事项 |
| --- | --- |
| ![模拟工作状态](Previews/pill-expanded.png) | ![模拟待确认弹窗](Previews/pill-decision.png) |

## 使用

- 按住胶囊左右拖动，展开后也可以拖动顶部的状态图标、标题或空白处。松手后自动记住位置，重新打开应用或更换分辨率时，按可用宽度的相同比例放置。
- 靠近屏幕边缘时面板向内展开。刘海屏移出正中后，胶囊停在菜单栏下方，避开摄像头。点击菜单栏的胶囊图标，选择「恢复居中」可回到默认位置。
- 右侧依次是 agy、Claude Code、Codex。Codex 使用 ChatGPT 的白色结形图标。正在工作的工具外有旋转蓝环，左侧四根蓝色短线和展开后的工作标记同步起伏。开启系统「减弱动态效果」后，蓝环和短线保持静止。
- 灵动岛里的露露会眨眼，偶尔连眨两下，头部围绕正中轻轻左右摆动。开启「减弱动态效果」时头像正立、睁眼，保持静止。应用图标使用正立的露露头像。
- 工作时头像旁显示蓝色波形，有待确认事项时优先显示黄色数量。右侧的黄点表示待确认，绿点表示已完成，红点表示出错。同一工具有其他会话在运行时，黄点与蓝环同时显示。
- 鼠标移入时展开，移出时收起。点图钉固定展开，点向上的箭头收起。刘海屏优先使用内置显示器，普通屏幕使用主显示器。
- 点普通工具行可切到对应应用。终端优先选 Ghostty，其次是 iTerm2、终端。Codex 桌面会话切到本机 ChatGPT 或 Codex 应用。
- 收到待确认事件，顶部会展开「等你确认」卡片，显示工具和请求类型。它不抢键盘焦点，也不会在 4 秒后消失。多项请求按顺序显示，点「去确认」或「5 分钟后提醒」后展示下一项。点待确认的工具行或菜单栏「查看待确认项」可以重新打开。
- 「去确认」会尝试打开对应的 Codex 桌面会话。agy 和命令行工具会切到终端，需自行选中相应标签页。实际申请内容、选项和授权都在原应用中查看和处理。点「去确认」不会发送回答或授权指令。
- 点「5 分钟后提醒」，到时仍未处理才会重弹。收到用户回复、任务结束或中止事件后，弹窗自动撤下。延后记录只保存在本次运行中。重启后，仍能从本地记录识别的未决请求会重新出现。
- 普通完成、错误或中断提醒约显示 4 秒。菜单栏的胶囊图标可预览提醒、暂停提醒、开关提示音、开启通知中心、隐藏或退出。首次开启「发送到通知中心」时，macOS 会询问权限。隐藏时仍在读取状态，退出后停止。
- 需要在其他位置使用时，可以退出后将整个 app 复制到「应用程序」。不会自动安装服务或修改登录项。

## 本地读取范围

| 工具 | 本地来源 | 判断依据 |
| --- | --- | --- |
| agy | `~/.gemini/antigravity-cli` 下的 `conversation_summaries.db` 和 `conversations/*.db` | 顶层会话运行标记、最近一步的状态和时间 |
| Claude Code | `~/.claude/sessions/*.json` 与 `~/.claude/projects/*/*.jsonl` | 本机活动会话、用户回合、工具类型、停止原因及异常标记 |
| Codex | `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` | 回合开始、工具调用、显式提问、完成、中断与错误事件 |

程序只读本地记录。解析 JSONL 时会在内存中处理含对话的记录行，不展示或保存正文，不上传数据，不安装 hooks，不修改三个工具的配置。通知只包含工具名、状态和数量。菜单选项保存在应用自己的偏好设置中。

每约 1.4 秒检查已知会话，约每 5 秒查找新文件。初次读取最多查看 Claude Code 最近 1 MiB、Codex 最近 8 MiB 和文件头，跳过超过 1 MiB 的单行。启动前的完成记录不会补发通知。最近的结束状态保留 10 分钟。待确认事件最长保留 30 分钟，其他活动会话连续 30 分钟无新事件后显示空闲。空闲表示近期没观察到工作事件，不能据此判断程序是否退出。

客户端未写入等待或审批事件时，灵动岛可能漏报。普通聊天文本中的提问不会触发弹窗。Codex 的异步提问按下一条用户消息或任务结束判断已处理，无法区分用户补充说明与正式回答。

## 本地构建与验证

在本目录运行以下命令。使用 Apple 的 Swift 工具链、AppKit、SwiftUI 和 SQLite，无第三方运行时依赖。构建脚本优先使用本机已有的 macOS 26.5 SDK。

```sh
bash Tools/test.sh
bash Tools/build.sh
bash Tools/preview.sh
"Agent Island.app/Contents/MacOS/AgentIsland" --status
```

`Previews` 是原生界面在模拟状态下的截图，分别覆盖刘海屏和普通屏幕。运行 `bash Tools/preview.sh --motion` 可导出[露露动图](Previews/lulu-motion.gif)和[表情分帧](Previews/lulu-poses.png)。

运行 `bash Tools/build.sh --dmg` 可在临时目录编译两个架构，合并签名后在项目目录生成只读 DMG，校验映像并输出 SHA-256。打包不会替换本机 app，若已有同名 DMG，请先移走。
