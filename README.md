# 任务便利贴

在 Mac 菜单栏查看多个 Codex 任务的进度和用时，点击任务就能回到原对话

**[下载 Mac 版](https://github.com/yige-yige/codex-task-note/releases/latest/download/CodexTaskNote-macOS.dmg)** · [在线演示](https://yige-yige.github.io/codex-task-note/#demo) · [发行说明与校验值](https://github.com/yige-yige/codex-task-note/releases/latest)

适用于 M 系列 Mac · macOS 14 及以上 · 需安装 Codex 桌面 App

<img src="docs/media/note.png" width="420" alt="竞品定价对照已完成，文献方法对照仍在进行">

## 安装

1. 打开下载的 DMG，把「任务便利贴」拖进「应用程序」
2. 打开 Codex 桌面 App，再启动「任务便利贴」
3. 点击菜单栏的「N 项待处理」展开便利贴，点图钉可固定在桌面

当前版本为临时签名，未经 Apple 公证 · [首次打开被拦截怎么办？](https://yige-yige.github.io/codex-task-note/#install)

## 怎么用

- **看进度**　每个对话占一行，显示当前状态和本轮用时，发新指令后重新计时
- **处理结果**　悬停在「等我审阅」的任务上，点 ✓ 结束本轮，或点书签留到「待推进下一步」
- **工作回顾**　间隔至少一小时再给 Codex 发消息，便利贴会自动整理上次的成果，点开回顾可按主题返回对话

菜单栏只统计「等我审阅」和「待推进下一步」，加书签不改变总数

## 隐私与同步

便利贴以只读方式访问本机 Codex 记录，工作回顾默认在本机生成，无需 API Key

<details>
<summary>云端回顾会发送什么？</summary>

在「…」→「工作回顾设置…」开启云端后，每次回顾最多选 3 个对话，发送过滤后的问答片段，面板关闭时也可能发送

- **云端试用**　需邀请，不发送对话标题，费用由试用提供方承担
- **个人 Key**　问答片段连同标题直发百炼（北京），按个人账号计费，Key 保存在 Mac 钥匙串

</details>

<details>
<summary>同步范围与限制</summary>

- 仅支持本机 Codex 桌面 App，不含网页端和远程云任务
- 等待你输入的任务仍显示「本轮进行中」
- 只查看对话或收到后台回复，不会触发工作回顾
- 断连时保留上次同步时间、任务列表和工作回顾
- 本项目为独立社区工具，Codex 更新本地数据结构后可能需要重新适配

实测环境为 Apple M2、macOS 27.0.1、Codex 26.1209.41427

</details>

<details>
<summary>从源码运行、测试与打包</summary>

未安装 Apple 命令行工具时，先运行 `xcode-select --install` 并完成安装

```sh
git clone https://github.com/yige-yige/codex-task-note.git
cd codex-task-note
./build.sh
open "build/Codex 便利贴.app"
```

在仓库根目录运行测试

```sh
./Tests/WorkReview/check.sh
python3 -m unittest discover -s TrialService
```

在 M 系列 Mac 上运行 `./package-dmg.sh`，生成 `build/CodexTaskNote-macOS.dmg` 并输出 SHA-256

版本号和构建号取自 `Info.plist`，默认使用临时签名

如需签名、公证和装订票据，打包前请设置 `DEVELOPER_ID_APPLICATION` 签名身份和 `NOTARY_PROFILE` 钥匙串配置名

</details>

---

[MIT 许可](LICENSE) · 网页交互基于 [Lucian UX/UI #416](https://lucianlabs.dev/uxui-prompt/#416)（MIT）· 旧版插图由 Storyset 提供，按其许可使用（[Research paper](https://storyset.com/illustration/research-paper/bro)、[User research](https://storyset.com/illustration/user-research/bro)、[Programming](https://storyset.com/illustration/programming/bro)）
