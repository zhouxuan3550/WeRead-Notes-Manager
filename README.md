# 树懒书摘

把微信读书里的划线、想法和书评，变成一个真正可复习、可检索、可写作的个人阅读工作台。

如果你也有这种感觉：微信读书里收藏了很多句子，当时很受触动，过几天就沉进列表里，再也没被重新看见。**树懒书摘** 想解决的就是这件事：让你的书摘不只是“存起来”，而是能被重新遇见、重新组织、重新使用。

<p>
  <a href="https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v2.0"><strong>下载树懒书摘 2.0</strong></a>
  ·
  <a href="#主要功能">主要功能</a>
  ·
  <a href="#隐私与安全">隐私与安全</a>
  ·
  <a href="#本地开发">本地开发</a>
</p>
<img width="2154" height="1806" alt="1" src="https://github.com/user-attachments/assets/015d6c91-5701-40ee-8a35-7e88769b74d6" />
<img width="2154" height="1806" alt="2" src="https://github.com/user-attachments/assets/9814ddd7-bb7b-4b56-ad5e-b6fdfdabaabc" />


## 2.0 的变化

首页直接进入书摘和待复习队列。书架、章节、摘录和想法使用统一的阅读布局，提供四种配色。同步会识别已导入笔记的变化，并保留本地修改。备份使用包含已提交 WAL 内容的独立快照。升级前建议先备份。

## 适合谁

- 微信读书里有大量划线、想法和书评，但很少回看的读者
- 想把读书笔记沉淀成文章、选题、复习材料的人
- 希望拥有一个本地优先、结构清晰的个人书摘库的人
- 不想再在微信读书、文档、笔记软件之间反复复制粘贴的人

## 为什么做它

大多数读书笔记工具都停在“收集”。但阅读真正有价值的部分，往往发生在第二次、第三次回看时。

树懒书摘围绕三个动作设计：

1. **同步**：把微信读书里的书摘集中到本地。
2. **整理**：按书籍、标签、收藏、复习状态组织内容。
3. **再利用**：搜索、复习、导出、AI 问答和写作辅助，让书摘继续产生价值。

## 主要功能

### 微信读书同步

通过微信读书 Skill API Key 导入书籍、划线、想法和书评。导入时支持跳过重复笔记，也可以过滤笔记过少的书，避免书架被零散内容淹没。

应用启动后不会自动拉取微信读书内容，你可以先直接进入书摘库阅读，需要更新时再从首页或导入面板手动同步。

### 书籍中心

按书组织所有笔记，快速查看一本书里的划线、想法、章节和收藏内容。适合做单本书复盘，也适合在写作前重新翻材料。

### 温故复习

首页会从你的笔记里挑出值得重看的内容。你也可以进入复习队列，专门处理未复习、收藏或随机笔记。

### 搜索与筛选

支持按书名、作者、正文、想法内容搜索，并结合收藏、未复习、类型等条件缩小范围。找一句曾经划过的话，不再靠记忆硬翻。

### AI 问答与写作

支持 OpenAI、DeepSeek、GLM、MiniMax、阿里云百炼和豆包。你可以围绕一条或多条笔记提问、总结、提炼行动建议，也可以把书摘整理成文章素材。

### 阅读报告

按书生成阅读报告，自动整理主题、高密度章节和精选摘录，帮助你快速回看一本书真正留下了什么。

### 导出中心

支持导出 Markdown、Obsidian、PDF、DOCX、Epub 等格式，方便继续进入你已有的知识库或写作流程。

### 本地优先

树懒书摘是一款免费开源的 macOS 原生应用，使用第三方 AI 服务可能产生费用。API Key 等敏感信息不会打进安装包，运行时配置保存在你的本机环境中。

## 隐私与安全

- 安装包不包含你的微信读书 Key 或任何 AI API Key。
- API Key 保存到 macOS Keychain，不会写入仓库、README 或 DMG 构建脚本。
- 书摘数据默认保存在本机 Application Support 目录。
- iCloud Drive 启动自动上传默认关闭；也可手动上传。云端快照是 JSON，应用不另加密。恢复本地数据库前会创建回退副本，重启时才应用恢复。
- AI 功能只在你主动点击问答、总结或写作相关操作时调用对应供应商接口；发送内容取决于你选择的笔记和问题。
- 2.0 安装包使用本地临时签名（ad-hoc），未通过 Apple 公证。macOS 可能阻止首次打开。

## 下载安装

适用于 macOS 14 及以上版本。请在「关于本机」查看芯片类型，升级前建议先备份书摘库。

- [Apple Silicon（M 系列）下载](https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v2.0/SlothBookNotes-2.0-arm64.dmg)
- [Intel Mac 下载](https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/download/v2.0/SlothBookNotes-2.0-x86_64.dmg)

[查看 2.0 发布说明和校验值](https://github.com/zhouxuan3550/WeRead-Notes-Manager/releases/tag/v2.0)

## 本地开发

```bash
swift build
swift run WeReadNotesManager
```

## 打包

项目提供了可复用的 DMG 打包脚本：

```bash
scripts/package_dmg.sh 2.0 arm64
scripts/package_dmg.sh 2.0 x86_64
```

生成的安装包会输出到 `dist/2.0/` 目录。同名文件已存在时会停止，避免覆盖以前的构建。

## 状态

当前源码版本是 `2.0`，可下载版本以 Releases 为准。核心流程已覆盖同步、书籍整理、复习、搜索、导出和 AI 辅助；仍建议在大规模导入前保留本地备份。

欢迎提交 issue，尤其是同步失败、导入异常、界面错位和崩溃日志。

## License

MIT License. See [LICENSE](LICENSE) for details.
