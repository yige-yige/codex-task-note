# 任务便利贴

同时跑几个 Codex 任务，也能心里有数。一个本地运行的 macOS 菜单栏工具，显示各对话的最新轮次、用时和待处理数量。

![任务便利贴的原生界面与演示文档](docs/media/desktop.png)

点击菜单栏展开，图钉可固定窗口。看完一轮后，点 ✓ 结束，或点书签留在「待推进下一步」分组。新指令会让同一行重新计时。

## 安装

本机需要 macOS 14 或更新版本、Codex 桌面 App 以及 Apple 命令行工具（首次可运行 `xcode-select --install`）。

```sh
git clone https://github.com/yige-yige/codex-task-note.git
cd codex-task-note
./build.sh
open "build/Codex 便利贴.app"
```

打开桌面 Codex，菜单栏会显示「N 项待处理」。请保留构建出来的 App，也可以把它移入个人 Applications 文件夹。

## 兼容性

本项目是独立的社区工具，已验证环境为 Apple Silicon、macOS 27.0.1 和桌面版 26.1120.50957。它只读本机 Codex 数据库和轮次时间记录，数据结构可能随版本变化。同步不可用时显示「同步暂停」。阻塞输入仍归入进行中，待处理数统计等我审阅和待推进。网页端与远程云任务未接入。

## 验证

`observations.jsonl` 保留了两项真实桌面任务的状态变化，标识已匿名化。从仓库根目录运行：

```sh
swiftc Sources/Source.swift Sources/Store.swift Tests/ReviewChoices/main.swift -o build/review-check
build/review-check
```

## 构建发行包

在 Apple Silicon Mac 上安装 Apple 命令行工具后，运行 `./package-dmg.sh`。脚本从源码重新构建，生成含应用和「应用程序」快捷方式的 `build/CodexTaskNote-macOS.dmg`，校验镜像并输出 SHA-256。版本号和构建号取自 `Info.plist`。

默认使用临时签名。具备 Apple 发布凭据的维护者可设置 `DEVELOPER_ID_APPLICATION` 为 Developer ID Application 签名身份，设置 `NOTARY_PROFILE` 为 notarytool 钥匙串配置名，再运行同一脚本完成签名、公证和票据装订。
