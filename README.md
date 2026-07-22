# TermLens（术镜）

一个支持 macOS 与 Windows 的桌面术语解释工具。选中文字后，光标附近会出现解释入口或解释窗；它可调用大语言模型进行术语解释、翻译或长文本拆解。macOS 版还可保存进 Obsidian，并在写入前检查已有标题、别名和缩写，避免创建重复词条。

## 当前 MVP

- 启动时显示 Dock 图标和主窗口；关闭主窗口后继续在菜单栏后台运行。
- 点击 Dock 图标或菜单栏中的“打开主窗口”可以随时恢复主窗口。
- 通过 macOS 辅助功能读取任意应用中的选中文字与附近上下文。
- 当焦点控件不提供全文时，会从鼠标所在的 Accessibility 元素、父级与附近文本节点补取段落语境。
- 鼠标选词后显示悬浮入口；悬停后打开解释卡片。
- 仅拖选、双击/三击选词和 Shift 扩选会触发；普通单击只清除旧悬浮入口。
- 支持添加多个 OpenAI-compatible Provider，自定义 Base URL 和模型 ID。
- API Key 只存入 macOS 钥匙串。
- Obsidian 知识库会在后台建立本地稀疏向量索引；冷启动时优先用文件名/词条名快速命中，不阻塞模型请求。
- DeepSeek 官方 API 默认关闭思考模式并使用流式返回；首段生成后立即展示，完整结果继续补齐。
- 相同词语与语境会命中内存缓存，重复查询无需再次等待模型。
- 解释正文支持拖选复制，标题栏可一键复制全文；相关概念可点击并在相邻新卡片中继续解释。
- 解释按领域写入 `Vault/TermLens/领域/词条.md`，目录可配置。
- 保存前扫描 Markdown frontmatter 中的 `title`、`alias`、`aliases`；匹配时阻止重复写入。
- 只为知识库中真实存在的相关概念添加 Obsidian 双链。

## 构建与运行

```bash
cd /Users/mac/Desktop/开发/TermLens
./scripts/build-app.sh
open /Applications/TermLens.app
```

## 打包分享

```bash
cd /Users/mac/Desktop/开发/TermLens
./scripts/package-release.sh arm64
./scripts/package-release.sh x86_64
```

脚本会在 `release/` 生成对应架构的 `.dmg`、`.pkg` 和 SHA-256 校验文件。支持 `arm64`（Apple Silicon）和 `x86_64`（Intel）。当前构建使用本机 ad-hoc 签名，未经过 Apple Developer ID 公证；接收方首次打开可能需要在“系统设置 → 隐私与安全性”中确认打开。

## Windows（实验性原生版）

Windows 10/11 版位于 [`windows/TermLens.Windows`](windows/TermLens.Windows)，采用 .NET 8 WPF。它具备通知区域后台驻留、跨应用拖选读取、光标旁解释窗，以及术语解释、英文翻译与长文本分析。

在 Windows 安装 .NET 8 SDK 后运行：

```powershell
cd windows/TermLens.Windows
dotnet publish -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:PublishTrimmed=false
```

Windows MVP 暂未实现 macOS 版的 Accessibility 上下文采集、本地 Obsidian RAG/保存/去重、相关概念子卡片与流式首段显示；详情见 [`windows/README.md`](windows/README.md)。

需要单独验证 macOS 去重、分类、双链与响应解析时，可运行：

```bash
/Applications/TermLens.app/Contents/MacOS/TermLens --self-test
```

首次运行会打开设置并请求“辅助功能”权限。请在设置中：

1. 填写 Provider 的 Base URL、模型 ID 和 API Key。
2. 点击“测试解释”，确认模型返回正常。
3. 选择 Obsidian Vault 根目录。
4. 关闭设置窗口；TermLens 会继续在菜单栏后台运行。

## Provider 示例

Base URL 应指向服务的 OpenAI-compatible API 根路径，TermLens 会自动补全 `/chat/completions`。本地 Ollama 等不需要鉴权的服务可以留空 API Key。

## 已知边界

- 标准 Accessibility 取词失败时会自动模拟复制，并在读取后完整恢复原剪贴板。Canvas、图片和完全禁止复制的内容仍需要后续增加 OCR 兜底。
- 当前去重是确定性的标题/别名/缩写匹配。它宁可阻止明显重复，也不会擅自改写已有笔记；语义相似词条的合并审阅会作为下一阶段功能。
- 直接构建得到的是本机 ad-hoc 签名应用，适合开发测试。分发给其他用户前需要 Developer ID 签名、公证和稳定的 Bundle ID。
- 本机构建使用稳定的 designated requirement；首次授权新版辅助功能权限后，后续覆盖更新不再因二进制哈希变化而自动失效。

## 许可证

本项目采用 [MIT License](LICENSE)。
