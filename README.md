# 任务便利贴

同时跑几个 Codex 任务，也能心里有数。一个本地运行的 macOS 菜单栏工具，显示各对话的最新轮次、用时和待处理数量。

![任务便利贴的原生界面与演示文档](docs/media/desktop.png)

点击菜单栏展开，图钉可固定窗口。拖动右下角可以调整大小，在「…」中可恢复默认大小。看完一轮后，点 ✓ 结束，或点书签留在「待推进下一步」分组。新指令会让同一行重新计时。

## 安装

[下载 Mac 版](https://github.com/yige-yige/codex-task-note/releases/latest/download/CodexTaskNote-macOS.dmg)（Apple Silicon）。打开 DMG，把「任务便利贴」拖进「应用程序」，打开 Codex 桌面 App 后启动便利贴，在菜单栏点击「N 项待处理」。

此版本使用临时签名，未经 Apple 公证。第一次打开可能需要在「系统设置 → 隐私与安全性」中确认。查看[安装说明](https://yige-yige.github.io/codex-task-note/#install)及[发行说明与校验值](https://github.com/yige-yige/codex-task-note/releases/latest)。

<details><summary>从源码安装</summary>

本机需要 Apple 命令行工具。未安装时先运行 `xcode-select --install` 并完成安装。已安装时直接执行以下命令。

```sh
git clone https://github.com/yige-yige/codex-task-note.git
cd codex-task-note
./build.sh
open "build/Codex 便利贴.app"
```

</details>

## 兼容性

本项目是独立的社区工具，已验证环境为 Apple Silicon、macOS 27.0.1 和桌面版 26.1209.41427。它只读本机 Codex 数据库和轮次时间记录，数据结构可能随版本变化。Codex 在后台或空闲时也会刷新。读取中断时保留上次成功同步的列表和时间，Codex 退出后保留最后一次任务快照与工作回顾。阻塞输入仍归入进行中，待处理数统计等我审阅和待推进。网页端与远程云任务未接入。

## 工作回顾

连续至少 60 分钟没有桌面对话中的用户消息，之后再次发送消息时，便利贴整理上一段工作。按对话聚合这一段里实际产出的结果，包括此前已创建、在这段时间内才出结果的对话。回顾默认折叠，点开即可标记已读。断开 Codex 后保留最后一次同步及回顾。只有本机空闲且没有回顾时才显示已启用的鼓励语。单纯查看、后台输出和连接重试不会触发回顾。

默认本地整理。打开便利贴右上角的「…」→「工作回顾设置…」，从「仅本机」「云端试用」「个人 Key」中选择。点「何时生成？」可查看触发条件。使用试用邀请时，先确认服务地址再启用。个人 Key 保存到 Mac 钥匙串，需授权时点「授权并启用」，用示例验证通过后生效。跨对话、后台生成会在设置里说明；已选择的模式和钥匙串项可复用。每段最多三个独立、经过滤的云端请求，其他有据可查的主题仍可在本地显示。公开包中没有通用试用身份或供应商密钥。

## 验证

从仓库根目录运行：

```sh
./Tests/WorkReview/check.sh
python3 -m unittest discover -s TrialService
```

## 构建发行包

在 Apple Silicon Mac 上安装 Apple 命令行工具后，运行 `./package-dmg.sh`。脚本从源码重新构建，生成含应用和「应用程序」快捷方式的 `build/CodexTaskNote-macOS.dmg`，校验镜像并输出 SHA-256。版本号和构建号取自 `Info.plist`。

默认使用临时签名。具备 Apple 发布凭据的维护者可设置 `DEVELOPER_ID_APPLICATION` 为 Developer ID Application 签名身份，设置 `NOTARY_PROFILE` 为 notarytool 钥匙串配置名，再运行同一脚本完成签名、公证和票据装订。

网页中的演示标签交互基于 [Lucian UX/UI Prompt #416](https://lucianlabs.dev/uxui-prompt/#416)（MIT），保留了原作者署名。

仓库保留的旧版人物插图采用 Storyset 的 Bro 系列，按 Storyset 的素材许可使用。原图为 [Research paper](https://storyset.com/illustration/research-paper/bro)、[User research](https://storyset.com/illustration/user-research/bro) 和 [Programming](https://storyset.com/illustration/programming/bro)。
