<p align="center">
  <img src="Sources/WeReadNotesManager/Resources/SidebarLogo.png" width="84" alt="树懒读者">
</p>

<h1 align="center">树懒书摘</h1>

<p align="center"><strong>读过的书越来越多。哪几句话，值得放在一起再读一遍？</strong></p>

<p align="center">
  把微信读书的划线和想法收进 Mac，跨书搜索，围绕一个问题重读，写成带出处的札记。<br>
  免费开源 · macOS 14+ · 本地书摘库 · AI 可选 · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v4.3/SlothBookNotes-4.3-arm64.dmg"><strong>下载 4.3 · Apple Silicon（M 系列）</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v4.3/SlothBookNotes-4.3-x86_64.dmg"><strong>下载 4.3 · Intel</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v4.3">更新说明与校验值</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v4.3/home.png">
  <img alt="树懒书摘 4.3 今日页：重读李白的《行路难》，回到最近读过的书，翻看往日想法" src="docs/screenshots/v4.3/paper.png" width="100%">
</picture>

<p align="center"><sub>树懒书摘 4.3 · 今日书摘、继续阅读与时光回顾 · 本页截图均来自 macOS 原生应用的示例书库</sub></p>

> **从 3.x 升级？** 先做完整本地备份并退出旧版。4.3 首次打开会迁移书库。回退时请恢复升级前的备份，不要用旧版直接打开已迁移的数据库。[查看更新日志](CHANGELOG.md)

## 先有方向，还是先走？

李白站在岔路口，问「多歧路，今安在？」。陶渊明笔下的渔人沿溪而行，早已「忘路之远近」。鲁迅又写，走的人多了，也便成了路。

这三段话原本散在三本书里。现在，在搜索里勾选它们，点 **「留作问题」**，就能把它们排在一起，写下你此刻的答案。

![已存问题：将《故乡》《行路难》《桃花源记》放在一起阅读，记录自己现在的看法](docs/screenshots/v4.3/question.png)

过几个月，再打开这个问题。你可以重读三条书摘，对照过去的看法，也可以订阅关键词，把新读到的段落补进来。整个过程都不需要 AI。

## 忘了书名，只记得一个「路」字

搜「路」，这份示例库里会出现 4 本书、5 条结果。连苏轼的《定风波》也在其中。原词里没有「路」，命中的是你写的那句想法：**「下次雨天走路时，记得再读一遍。」**

![搜索结果按书分组，分别命中个人想法、篇名和划线](docs/screenshots/v4.3/search.png)

记不清原句时，试试本地语义搜索。也可以按书、章节、收藏或有无想法缩小范围。打开书摘后，上一条和下一条沿用列表顺序。按 `⌘K` 能从其他页面查找书名、笔记和功能。

## 只问这几条，答案可以回到原文

选中 1 至 16 条书摘，点 **「只问所选」**。你可以先核对要发送的内容，决定是否附带个人想法。它不会带入普通阅读助手的对话历史。

![暗夜森林主题：在同一个问题旁勾选三条书摘，核对之后再发送](docs/screenshots/v4.3/scope.png)

平时读到一句想追问的话，按 `⌘J` 打开阅读助手。让它跟随当前书摘，或固定两段原文，问一句「鲁迅和李白写到的路，有什么不同？」。

![阅读助手对照《故乡》和《行路难》，给出带编号的回答](docs/screenshots/v4.3/assistant.png)

<p align="center"><sub>示例回答由本机 Ollama（gemma4:31b）生成。展开引用即可核对原文。</sub></p>

想写得更长？点 **「写成札记」**，把问题和选材带进文稿。可以自己写，也可以核对模型和提示词后再生成初稿。文稿自动保存在本机，支持版本回看，最后连同出处导出 Markdown 或 Word。

## 每天几分钟，重新遇见读过的书

| [复习](docs/screenshots/v4.3/review.png) | [时光回顾](docs/screenshots/v4.3/memory.png) |
| :--- | :--- |
| [![先读原文，再翻面查看想法](docs/screenshots/v4.3/review.png)](docs/screenshots/v4.3/review.png) | [![按日期对照旧想法和最近的摘录](docs/screenshots/v4.3/memory.png)](docs/screenshots/v4.3/memory.png) |
| 先看原文，再翻出想法。可以从每天 5 条开始，也可以在收藏里挑几条单独复习。 | 搜同一个主题，看看自己当年怎么想，再补一句今天的看法。 |

| [按章重读](docs/screenshots/v4.3/reader.png) | [阅读报告](docs/screenshots/v4.3/period.png) |
| :--- | :--- |
| [![《呐喊》的篇目与书摘列表](docs/screenshots/v4.3/reader.png)](docs/screenshots/v4.3/reader.png) | [![按月查看书籍、摘录、收藏和复习趋势](docs/screenshots/v4.3/period.png)](docs/screenshots/v4.3/period.png) |
| 从目录跳到某一章，沿着划线重读。长段落可以切到专注阅读，调整字号和行距。 | 看月报或年报。分享长图默认只带统计，书名、原文和批注由你选择是否附上。 |

## 第一次使用

1. 在苹果菜单的「关于本机」查看芯片，[下载对应的 DMG](https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v4.3)。升级前先备份书摘库，退出旧版，再将树懒书摘拖入「应用程序」。
2. 在首页打开「导入文件」。可以用[微信读书 Skill API Key](https://weread.qq.com/r/weread-skills) 同步，也可以直接导入 TXT、普通文本或 Markdown 文件。读纸质书时，还能在「纸书校对台」识别和校对多页图片或 PDF。
3. 先搜一个你记得的词，或试试今天的 5 条复习。以后启动直接读本地书摘，需要更新时再点「同步」。

> 4.3 使用本地临时签名（ad-hoc），尚未通过 Apple 公证。macOS 可能阻止首次打开。

## 书摘和想法存在哪里？

- **本机**：书摘库默认保存在 Mac 的 Application Support 目录。全文检索、语义搜索和复习无需 AI 密钥。系统句向量不可用时，仍可使用文字检索。稿件会保留选材时的副本，删除书摘不会自动清除已有草稿、对话或备份。
- **Markdown 书库**：每本书一个文件。写入前预览变更与冲突，只更新应用生成的区域，不会把外部修改反向同步到应用。
- **备份和导出**：可导出 Markdown、PDF、DOCX、EPUB 或 Anki 文本。iCloud Drive 自动上传默认关闭；手动上传或启用后，书摘快照以 JSON 保存，应用不另行加密。
- **可选 AI**：可连接本机 Ollama，也可自行配置 OpenAI、DeepSeek、GLM、MiniMax、阿里云百炼或豆包。云端调用会把问题、相关书摘和想法等上下文发送给所选服务商，可能产生费用。「只问所选」、跨书问答和生成初稿默认不附带个人想法，普通助手按其设置取材。请结合引用核对原文。
- **同步兼容检查**：使用过微信读书同步后，应用会在后台定期从 GitHub 读取[腾讯官方 Skill](https://github.com/Tencent/WeChatReading/tree/main/skills) 的公开版本与接口说明。检查不发送 API Key 或书摘，不会下载或执行远程代码。手动同步时才读取微信读书笔记。若官方改变鉴权方式、关键字段或主版本，仍可能需要更新应用。
- **密钥**：保存的微信读书和 AI 密钥使用 macOS 钥匙串，安装包不附带可用密钥。

## 开发与反馈

发现问题？欢迎[提交 Issue](https://github.com/zhouxuan3550/WeRead-Notes-Manager/issues/new)，附上 macOS 版本、芯片类型和复现步骤。请隐去私人书摘和密钥。

<details>
<summary>从源码运行、测试和打包</summary>

```bash
swift build
swift test
swift run WeReadNotesManager
```

项目提供了可复用的 DMG 打包脚本：

```bash
scripts/package_dmg.sh 4.3 arm64
scripts/package_dmg.sh 4.3 x86_64
```

生成的安装包会输出到 `dist/4.3/` 目录。同名文件已存在时会停止，避免覆盖以前的构建。

</details>

[更新日志](CHANGELOG.md) · [MIT 开源许可](LICENSE)
