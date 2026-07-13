import Foundation

struct ProviderConfiguration: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var baseURL: String
    var model: String

    init(
        id: UUID = UUID(),
        name: String = "OpenAI-compatible",
        baseURL: String = "https://api.openai.com/v1",
        model: String = ""
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.model = model
    }
}

struct Explanation: Codable, Equatable {
    var title: String
    var aliases: [String]
    var domain: String
    var oneLine: String
    var definition: String
    var whyItMatters: String
    var inContext: String
    var example: String
    var keywords: [String]
    var relatedConcepts: [String]
    // 新增字段（全部有默认值，向后兼容旧缓存/旧笔记）
    var translation: String = ""           // 英文选区的中文译文；非英文时为空
    var passageSummary: String = ""        // 长文本的整段简单分析
    var termBreakdown: [TermEntry] = []    // 长文本拆解出的术语（term 模式为空）
    var textFallback: String = ""          // 模型返回非 JSON 时的纯文本回退

    static func fallback(for source: String, text: String) -> Explanation {
        Explanation(
            title: source,
            aliases: [],
            domain: "通识",
            oneLine: text,
            definition: text,
            whyItMatters: "",
            inContext: "",
            example: "",
            keywords: [],
            relatedConcepts: []
        )
    }

    /// 判定本次解释属于单术语还是长文本。
    /// 空文本默认按 term 处理（不影响 UI 渲染分支）。
    var mode: ExplanationMode {
        termBreakdown.isEmpty && passageSummary.isEmpty ? .term : .passage
    }

    var copyableText: String {
        var sections: [String] = []
        sections.append(title)
        sections.append(oneLine)
        if !translation.isEmpty {
            sections.append("译文")
            sections.append(translation)
        }
        if !passageSummary.isEmpty {
            sections.append("整段分析")
            sections.append(passageSummary)
        }
        if !termBreakdown.isEmpty {
            sections.append("术语拆解")
            sections.append(termBreakdown.map { "· \($0.term)\($0.translated.isEmpty ? "" : "（\($0.translated)）") — \($0.gloss)" }.joined(separator: "\n"))
        }
        if !definition.isEmpty {
            sections.append("它是什么")
            sections.append(definition)
        }
        if !whyItMatters.isEmpty {
            sections.append("为什么重要")
            sections.append(whyItMatters)
        }
        if !inContext.isEmpty {
            sections.append("当前语境")
            sections.append(inContext)
        }
        if !example.isEmpty {
            sections.append("例子")
            sections.append(example)
        }
        if !relatedConcepts.isEmpty {
            sections.append("相关概念")
            sections.append(relatedConcepts.joined(separator: "、"))
        }
        return sections.joined(separator: "\n\n")
    }
}

/// 长文本拆解出的单个术语条目。
/// `detail` 由用户在卡片中点击「深入」时懒加载填充。
struct TermEntry: Codable, Equatable, Identifiable {
    var term: String
    var translated: String
    var gloss: String
    var detail: String = ""
    // 以下两个字段仅用于 UI 状态，不参与 Codable 持久化（设为可编码会让 JSONDecoder 报错）。
    // 因此把它们放在结构体里但仍参与 Equatable —— 解码时它们为默认值 false。
    var isExpanded: Bool = false
    var isLoadingDetail: Bool = false

    var id: String { term }
}

/// 解释模式：单术语/短语 或 长文本。
enum ExplanationMode: Equatable {
    case term
    case passage
}

struct SelectionCapture: Equatable {
    let text: String
    let surroundingText: String
    let mouseLocation: CGPoint
}

struct IndexedNote: Equatable {
    let title: String
    let aliases: [String]
    let url: URL
}

enum SaveOutcome: Equatable {
    case created(URL, relatedCount: Int)
    case alreadyExists(IndexedNote)
}

enum ExplanationLoadState: Equatable {
    case idle
    case loading
    case streaming
    case loaded
    case failed(String)
}

enum SaveState: Equatable {
    case idle
    case saving
    case saved(String)
    case duplicate(String, URL)
    case failed(String)
}
