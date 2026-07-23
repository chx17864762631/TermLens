# TermLens（术镜）

> 选中即懂，随处可查 —— 一个跨平台的桌面术语解释工具。

**TermLens（术镜）** 在你选中文字后，光标附近会弹出解释卡片，调用大语言模型即时解释术语、翻译英文或拆解长文本。不预设行业词典：无论你关注半导体、法律、AI、生物医药还是其他领域，它都能结合当前语境给出贴合阅读场景的解释。

支持 **macOS** 与 **Windows**。可接入 Obsidian 知识库，在解释时检索已有笔记，并将有价值的概念保存进 Vault。

---

## 功能展示

### 取词解释

在任何应用中选中文字，TermLens 会在光标附近弹出解释卡片，流式展示 AI 生成的结果——包含一句话释义、详细定义、为什么重要、当前语境分析和例子。

![取词解释](Assets/取词页面.png)

### 配置 API Provider

支持任意 OpenAI-compatible 接口（DeepSeek、OpenAI、Ollama 等），填写 Base URL、模型 ID 和 API Key 即可使用。

![配置页面](Assets/配置页面.png)

### 保存到 Obsidian

解释结果可一键保存到 Obsidian Vault。TermLens 会自动按领域分类创建 Markdown 笔记，包含 YAML frontmatter（title、aliases、tags、domain），并在写入前检查重复。

![保存到Obsidian](Assets/保存到obsidian功能.png)

保存成功后会在弹窗右下角显示状态提示：

![保存成功](Assets/保存到obsidian功能2.png)

### Obsidian 知识库集成

TermLens 在调用 AI 的同时会检索本地 Obsidian Vault 中的相关笔记，将匹配的知识片段注入提示词，让解释更贴合你的个人术语口径和已有结论。

知识库按 `Vault/TermLens/领域/词条.md` 组织，自动生成双链关联：

![Obsidian仓库](Assets/obsidian仓库.png)

![Obsidian词条](Assets/obsidian仓库中的词条.png)

---

## 核心特性

| 特性 | 说明 |
|------|------|
| **跨应用取词** | macOS 通过 Accessibility API 读取选中文字与上下文；Windows 通过 UI Automation + 剪贴板回退方案 |
| **流式解释** | 首段生成后立即展示，无需等待完整结果 |
| **多模式** | 短词→术语解释，英文→翻译，长段落→结构拆解 |
| **相关概念点击** | 解释中的相关概念可直接点击，在相邻新卡片中继续解释 |
| **内存缓存** | 相同词语与语境命中缓存，重复查询无需等待 |
| **多 Provider** | 支持 DeepSeek、OpenAI、Ollama 等任意 OpenAI-compatible 接口 |
| **Obsidian 集成** | 检索本地知识库 + 保存笔记（自动去重、YAML frontmatter、双链） |
| **流式响应修复** | 当 LLM 因 max_tokens 截断 JSON 时，自动修复不完整结构 |
| **微信公众号适配** | 自动检测并过滤微信复制时夹带的文章链接 |

---

## 下载与安装

### macOS

从 [Releases](https://github.com/DWLng/TermLens/releases) 下载最新 `.dmg` 文件，拖入 Applications 文件夹即可。

首次打开需要在「系统设置 → 隐私与安全性」中授予辅助功能权限。

### Windows

从 [Releases](https://github.com/DWLng/TermLens/releases) 下载最新 `TermLens.Windows.zip`，解压后运行 `TermLens.Windows.exe`。

程序启动后在通知区域常驻后台，选中文字即可触发解释。

---

## 构建

### macOS

```bash
cd TermLens
./scripts/build-app.sh
open /Applications/TermLens.app
```

打包发布：

```bash
./scripts/package-release.sh arm64   # Apple Silicon
./scripts/package-release.sh x86_64  # Intel
```

### Windows

需要 [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0)。

```powershell
cd windows/TermLens.Windows
dotnet publish -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:PublishTrimmed=false
```

生成的 `publish/TermLens.Windows.exe` 可直接运行。

---

## 配置指南

### 1. 设置 API

启动后打开设置窗口，填写：

- **Base URL**：API 地址（如 `https://api.deepseek.com/v1`）
- **Model**：模型 ID（如 `deepseek-chat`）
- **API Key**：你的 API 密钥

点击「测试解释」确认配置正确。

### 2. 接入 Obsidian（可选但推荐）

在设置中选择你的 Obsidian Vault 根目录。TermLens 会在该 Vault 的 `TermLens/` 目录下按领域组织笔记。

无需预先整理大量资料——先正常阅读，遇到真正有价值的术语或段落时再点击保存，知识库会随着实际工作自然成长。

### 3. 日常使用

- **短词**：选中术语获得快速解释
- **英文选区**：获取译文
- **长段落**：获得结构拆解与术语表
- **只保存会复用的内容**：保持阅读节奏，让知识库自然沉淀

---

## Provider 示例

| 服务 | Base URL | 备注 |
|------|----------|------|
| DeepSeek | `https://api.deepseek.com/v1` | 推荐，性价比高 |
| OpenAI | `https://api.openai.com/v1` | GPT-4o / GPT-4o-mini |
| Ollama（本地） | `http://localhost:11434/v1` | 无需 API Key |
| 硅基流动 | `https://api.siliconflow.cn/v1` | 国产模型聚合 |

---

## 已知限制

- Canvas、图片和完全禁止复制的区域需 OCR 兜底（计划中）
- 去重基于标题/别名/缩写的确定性匹配，语义相似词条的合并审阅为下一阶段功能
- Windows 版剪贴板回退方案在部分应用中可能获取不到选中文字（如 UWP 受限场景）
- macOS 构建使用 ad-hoc 签名，分发前需要 Developer ID 公证

---

## 许可证

本项目采用 [MIT License](LICENSE)。
