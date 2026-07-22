# TermLens for Windows（实验性原生版）

基于 .NET 8 WPF 的 Windows 实现，面向 Windows 10/11。它提供通知区域常驻、跨应用拖选后自动读取剪贴板、光标旁解释窗，以及术语解释/翻译/长文本分析三种模式。它不预设行业词典：半导体、法律、AI、生物医药或其他领域均以当前选区语境为优先。

## 构建

在 Windows 安装 [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0) 后：

```powershell
cd windows/TermLens.Windows
dotnet publish -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:PublishTrimmed=false
```

生成的可执行文件位于 `bin/Release/net8.0-windows/win-x64/publish/`。

## 使用与限制

1. 首次启动在设置页填写 OpenAI-compatible Base URL、模型 ID、API Key，然后点击“保存配置”。
2. 关闭设置页不会退出；右下角通知区域可重新打开或退出。
3. 在其他应用中**拖选**文字后松开鼠标，TermLens 会模拟 `Ctrl+C` 读取选区并尝试恢复剪贴板，随后在鼠标旁显示解释。
4. 当前 Windows MVP 尚未实现 macOS 版的 Accessibility 语境抓取、Obsidian RAG、笔记去重/保存、子概念卡片和流式首段显示。这些是下一阶段功能。
5. 因使用全局鼠标钩子和模拟复制，受权限限制的应用、远程桌面、图片/PDF Canvas 内容可能无法读取选区。

无需先有知识库即可使用。若希望解释逐渐贴近个人的项目背景、常用缩写与判断，可先在 Obsidian 新建空 Vault，按实际阅读逐步保存高价值概念；推荐方法见仓库根目录的 [个人知识库与使用指南](../docs/knowledge-base-guide.zh-CN.md)。Windows MVP 的 Obsidian 检索和保存功能仍在后续计划中。

> API Key 目前保存在 `%APPDATA%\\TermLens\\settings.json`，仅适用于 MVP 开发测试。正式版本应改用 Windows Credential Manager/DPAPI 并加入安装包签名。
