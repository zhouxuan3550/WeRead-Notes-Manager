<p align="center">
  <img src="Sources/WeReadNotesManager/Resources/SidebarLogo.png" width="84" alt="树懒读者">
</p>

<h1 align="center">树懒书摘</h1>

<p align="center"><strong>找回你划过的那句话，也找回当时的想法。</strong></p>

<p align="center">
  把微信读书的划线、想法和书评带到 Mac 上，跨书搜索，按章重读，间隔复习。<br>
  免费开源 · macOS 14+ · 本地存储 · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v2.0/SlothBookNotes-2.0-arm64.dmg"><strong>下载 2.0 · Apple Silicon</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v2.0/SlothBookNotes-2.0-x86_64.dmg"><strong>下载 2.0 · Intel</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v2.0">更新说明与校验值</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/v2.0/home.png">
  <img alt="树懒书摘 2.0 首页：今日温故展示《故乡》的划线、读书想法、待复习数量和最近阅读的七本书" src="docs/screenshots/v2.0/paper.png" width="100%">
</picture>

<p align="center"><sub>树懒书摘 2.0 · 今日温故 · 使用示例书摘展示</sub></p>

## 只记得一个「路」字，也能找到那一页

你记得划过一句写「路」的话，却忘了出自哪本书。搜一个「路」字，结果里有鲁迅的《故乡》，也有苏轼的《定风波》。

苏轼写的是「回首向来萧瑟处，归去，也无风雨也无晴」，怎么也搜到了？原来你在旁边写过一句：**「下次雨天走路时，记得再读一遍。」**

全局搜索会一起查找书名、作者、章节、划线和你的想法。结果按书分组，还能只看收藏或写过想法的段落。

![全局搜索：用“路”搜到四本书中的五条笔记，包括原文、篇名和自己的批注](docs/screenshots/v2.0/search.png)

## 当初为什么划下这句？

**想回到书里**，就从[书架](docs/screenshots/v2.0/shelf.png)打开一本书。左边选章节，中间浏览全书摘录，右边对照原文和自己的批注。翻到《故乡》那一页，你会看到，自己上次读到「路」时，记下的却是「希望」。

**只有几分钟**，就打开「今日温故」。先读原文，试着回想当时为什么划线，再按空格翻出自己的想法。根据这次回忆的难度，树懒书摘会安排下次复习。

| [按章重读 · 暗夜森林](docs/screenshots/v2.0/reader.png) | [沉浸复习 · 水墨灰](docs/screenshots/v2.0/review.png) |
| :---: | :---: |
| [![《呐喊》章节目录、全书摘录和当前批注并排显示](docs/screenshots/v2.0/reader.png)](docs/screenshots/v2.0/reader.png) | [![翻面重看《孔乙己》的批注，用四档评分安排下次复习](docs/screenshots/v2.0/review.png)](docs/screenshots/v2.0/review.png) |

## 写东西时，把读过的书用起来

- **收集素材**：把不同书里的段落加上同一个标签，写作时放在一起看。阅读报告也能帮你找到划线最密集的章节。
- **带着问题重读**：选中几条笔记，问 AI「这几段里的‘路’，各自指什么？」也可以提取要点、整理写作素材。AI 是可选功能，搜索和复习不需要 AI 密钥。
- **带走自己的笔记**：把收藏导出成 Markdown，接着在 Obsidian 里写；也可以导出 PDF、DOCX、EPUB，或生成可导入 Anki 的文本。

## 第一次使用

1. 在苹果菜单的「关于本机」查看芯片。M 系列选 **Apple Silicon**，Intel 处理器选 **Intel**。[下载对应的 DMG](https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v2.0)，把树懒书摘拖入「应用程序」。从旧版升级前，请先备份书摘库。
2. 点首页搜索框右侧的「导入文件」，打开「导入笔记」窗口。填入微信读书 Skill API Key 就能直接同步；也可以先导入微信读书导出的 TXT、普通文本或 Markdown 文件。纸质书可以用「OCR 拍书页」识别图片。
3. 搜一个你记得的词，或从「今日温故」开始。以后打开应用会直接读取本地书摘，不必等微信读书同步。需要更新时，点首页的「同步」即可。

> 2.0 安装包使用本地临时签名（ad-hoc），尚未通过 Apple 公证。macOS 可能阻止首次打开。

## 隐私与备份

- **本地书摘库**：数据默认保存在 Mac 的 Application Support 目录。恢复备份时先校验快照，重启后再应用，并保留恢复前的副本。
- **iCloud Drive**：启动时自动上传默认关闭。手动上传或开启自动上传后，书摘快照以 JSON 保存，应用不另行加密。
- **密钥与 AI**：安装包不内置微信读书或 AI 密钥，保存的密钥使用 macOS 钥匙串。使用 AI 问答、总结或写作功能时，相关笔记和问题会发送给所选服务商。支持 OpenAI、DeepSeek、GLM、MiniMax、阿里云百炼和豆包，第三方服务可能收费。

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
scripts/package_dmg.sh 2.0 arm64
scripts/package_dmg.sh 2.0 x86_64
```

生成的安装包会输出到 `dist/2.0/` 目录。同名文件已存在时会停止，避免覆盖以前的构建。

</details>

[更新日志](CHANGELOG.md) · [MIT 开源许可](LICENSE)
