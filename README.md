<p align="center">
  <img src="Sources/WeReadNotesManager/Resources/SidebarLogo.png" width="84" alt="树懒读者">
</p>

<h1 align="center">树懒书摘</h1>

<p align="center"><strong>微信读书里划过的那句话，写文章时还能找到吗？</strong></p>

<p align="center">
  在 Mac 上搜遍你的划线和批注，回到原书，看看当时怎么想，再把摘录带进今天的稿子。<br>
  免费开源 · macOS 14+ · 本地书摘库 · AI 可选 · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v3.2.1/SlothBookNotes-3.2.1-arm64.dmg"><strong>下载 3.2.1 · Apple Silicon（M 系列）</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v3.2.1/SlothBookNotes-3.2.1-x86_64.dmg"><strong>下载 3.2.1 · Intel</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v3.2.1">更新说明与校验值</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v3.2/home.png">
  <img alt="树懒书摘 3.2 今日阅读：重读书摘、追加新想法、开始今日复习，或回到最近读过的书" src="docs/screenshots/v3.2/paper.png" width="100%">
</picture>

<p align="center"><sub>树懒书摘 3.2 · 今日阅读 · 以下均为 macOS 原生界面，使用示例书库展示</sub></p>

## 一个「路」字，找到四本书里的五条笔记

你想写一篇关于选择的文章，记得在微信读书里划过几句有关「路」的话。输入一个字，鲁迅的《故乡》、李白的《行路难》和陶渊明的《桃花源记》都出来了。

结果里还有苏轼的《定风波》。原文只有「回首向来萧瑟处，归去，也无风雨也无晴」。命中的是你当时写的那句：**「下次雨天走路时，记得再读一遍。」**

![搜索“路”，结果按书分组，同时命中原文、篇名和读者批注](docs/screenshots/v3.2/search.png)

记不清原话时，试试**本地语义搜索**。还可以按书、章节、收藏或有无想法缩小范围。打开摘录看完上下文，返回时仍在原来的结果里。按 `⌘K` 可以从任意栏目查找书名、笔记和功能。

## 两位作者写的「路」，有什么不同？

打开《故乡》的一条摘录，按 `⌘J` 唤出阅读助手，再从「选材」里加入最近读过的《行路难》。**固定**这两条材料，追问两位作者的分歧；也可以切到**全库**寻找别的视角，或让助手**跟随**正在读的那一条。展开回答下方的引用，就能回到对应的书摘。

![在米黄纸主题下对照《故乡》的原文、个人想法和阅读助手](docs/screenshots/v3.2/assistant.png)

<p align="center"><sub>示例回答由本机 Ollama（gemma4:31b）生成，编号对应两条选定的摘录。</sub></p>

写到这里有了思路？在**写作工作台**输入主题，从相关书摘里挑选材料，自己写，或者请 AI 起草大纲。文稿会自动保存在本机，可以保留版本、回到旧稿，最后连同出处导出成 Markdown 或 Word。除了读书札记和书评，还提供公众号、小红书和口播稿等文体。

## 同一句话，今天再读有什么不同？

| [今日复习](docs/screenshots/v3.2/review.png) | [时光回顾](docs/screenshots/v3.2/memory.png) |
| :--- | :--- |
| [![今日复习中显示《故乡》原文，点击显示想法即可翻面](docs/screenshots/v3.2/review.png)](docs/screenshots/v3.2/review.png) | [![按时间翻看历年批注，对照旧想法与最近一次摘录](docs/screenshots/v3.2/memory.png)](docs/screenshots/v3.2/memory.png) |
| **只有几分钟**，就复习 5 条。先看原文，再翻出想法，按记忆难度安排下次复习。也可以选 15 条或自由模式。 | **想知道自己变了多少**，就搜同一个主题，把早年的批注和最近一次摘录放在一起看，再追加一条带日期的新想法。 |

| [按章重读](docs/screenshots/v3.2/reader.png) | [阅读报告](docs/screenshots/v3.2/period.png) |
| :--- | :--- |
| [![暗夜森林主题，章节、全书摘录与批注并排显示](docs/screenshots/v3.2/reader.png)](docs/screenshots/v3.2/reader.png) | [![月报展示摘录趋势、收藏、复习和主题，长图附加内容默认未勾选](docs/screenshots/v3.2/period.png)](docs/screenshots/v3.2/period.png) |
| 一边看章节，一边对照原文和批注。长段落可以切换到专注阅读，调整字号、行距和宽度，或另开窗口对照。 | 按月或按年回看阅读趋势。分享长图默认只有统计，原文、书名和批注由你选择是否附上。 |

## 第一次使用

1. 在苹果菜单的「关于本机」查看芯片，[下载对应的 DMG](https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v3.2.1)。升级前先备份书摘库，退出旧版，再将树懒书摘拖入「应用程序」。
2. 在首页打开「导入文件」。可以用[微信读书 Skill API Key](https://weread.qq.com/r/weread-skills) 同步，也可以直接导入 TXT、普通文本或 Markdown 文件。读纸质书时，还能用「OCR 拍书页」识别图片。
3. 先搜一个你记得的词，或试试今天的 5 条复习。以后启动直接读本地书摘，需要更新时再点「同步」。

> 3.2.1 使用本地临时签名（ad-hoc），尚未通过 Apple 公证。macOS 可能阻止首次打开。

## 书摘和想法存在哪里？

- **本机**：书摘库默认保存在 Mac 的 Application Support 目录。全文检索、语义搜索和复习无需 AI 密钥。系统句向量不可用时，仍可使用文字检索。稿件会保留选材时的副本，删除书摘不会自动清除已有草稿、对话或备份。
- **备份和导出**：可导出 Markdown、PDF、DOCX、EPUB 或 Anki 文本。iCloud Drive 自动上传默认关闭；手动上传或启用后，书摘快照以 JSON 保存，应用不另行加密。
- **可选 AI**：可连接本机 Ollama，也可自行配置 OpenAI、DeepSeek、GLM、MiniMax、阿里云百炼或豆包。云端调用会把问题、相关书摘和想法等上下文发送给所选服务商，可能产生费用。跨书分析会选取代表性材料，请结合引用核对原文。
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
scripts/package_dmg.sh 3.2.1 arm64
scripts/package_dmg.sh 3.2.1 x86_64
```

生成的安装包会输出到 `dist/3.2.1/` 目录。同名文件已存在时会停止，避免覆盖以前的构建。

</details>

[更新日志](CHANGELOG.md) · [MIT 开源许可](LICENSE)
