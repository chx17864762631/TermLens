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

    // MARK: - 容错解码
    //
    // 不用 Swift 自动合成的 Codable：合成版要求 JSON 必须包含所有 key 且类型严格匹配，
    // 一旦模型漏掉某个字段（如 term 模式不返回 translation）、把数组写成 null、或返回
    // 不一致的类型，整个 decode 就会抛错并退化成纯文本回退。
    //
    // 这里手写 init：每个字段都用 decodeIfPresent + 默认值兜底，字符串数组额外容忍
    // null / 单字符串 / 混合类型，确保只要 JSON 里有 title/oneLine/definition 之一就能用。
    private enum CodingKeys: String, CodingKey {
        case title, aliases, domain, oneLine, definition, whyItMatters
        case inContext, example, keywords, relatedConcepts
        case translation, passageSummary, termBreakdown, textFallback
    }

    init(
        title: String,
        aliases: [String],
        domain: String,
        oneLine: String,
        definition: String,
        whyItMatters: String,
        inContext: String,
        example: String,
        keywords: [String],
        relatedConcepts: [String],
        translation: String = "",
        passageSummary: String = "",
        termBreakdown: [TermEntry] = [],
        textFallback: String = ""
    ) {
        self.title = title
        self.aliases = aliases
        self.domain = domain
        self.oneLine = oneLine
        self.definition = definition
        self.whyItMatters = whyItMatters
        self.inContext = inContext
        self.example = example
        self.keywords = keywords
        self.relatedConcepts = relatedConcepts
        self.translation = translation
        self.passageSummary = passageSummary
        self.termBreakdown = termBreakdown
        self.textFallback = textFallback
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        oneLine = try c.decodeIfPresent(String.self, forKey: .oneLine) ?? ""
        definition = try c.decodeIfPresent(String.self, forKey: .definition) ?? ""
        whyItMatters = try c.decodeIfPresent(String.self, forKey: .whyItMatters) ?? ""
        inContext = try c.decodeIfPresent(String.self, forKey: .inContext) ?? ""
        example = try c.decodeIfPresent(String.self, forKey: .example) ?? ""
        translation = try c.decodeIfPresent(String.self, forKey: .translation) ?? ""
        passageSummary = try c.decodeIfPresent(String.self, forKey: .passageSummary) ?? ""
        textFallback = try c.decodeIfPresent(String.self, forKey: .textFallback) ?? ""

        aliases = Self.decodeStringArray(in: c, forKey: .aliases)
        keywords = Self.decodeStringArray(in: c, forKey: .keywords)
        relatedConcepts = Self.decodeStringArray(in: c, forKey: .relatedConcepts)

        // termBreakdown 容错：null / 缺失 / 单对象 / 数组 都要兜住。
        termBreakdown = []
        if c.contains(.termBreakdown) {
            if var arrayContainer = try? c.nestedUnkeyedContainer(forKey: .termBreakdown) {
                while !arrayContainer.isAtEnd {
                    if let entry = try? arrayContainer.decode(TermEntry.self) {
                        termBreakdown.append(entry)
                    }
                }
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(aliases, forKey: .aliases)
        try c.encode(domain, forKey: .domain)
        try c.encode(oneLine, forKey: .oneLine)
        try c.encode(definition, forKey: .definition)
        try c.encode(whyItMatters, forKey: .whyItMatters)
        try c.encode(inContext, forKey: .inContext)
        try c.encode(example, forKey: .example)
        try c.encode(keywords, forKey: .keywords)
        try c.encode(relatedConcepts, forKey: .relatedConcepts)
        try c.encode(translation, forKey: .translation)
        try c.encode(passageSummary, forKey: .passageSummary)
        try c.encode(termBreakdown, forKey: .termBreakdown)
        try c.encode(textFallback, forKey: .textFallback)
    }

    /// 容错解码字符串数组：容忍 null、单字符串、数字、对象数组里的字段。
    private static func decodeStringArray(in container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> [String] {
        guard container.contains(key) else { return [] }
        // 先试标准数组。
        if let array = try? container.decode([String].self, forKey: key) {
            return array.filter { !$0.isEmpty }
        }
        // 容忍 null：直接返回空。
        if (try? container.decodeNil(forKey: key)) == true {
            return []
        }
        // 容忍单字符串/数字：包成单元素数组。
        if let single = try? container.decode(String.self, forKey: key), !single.isEmpty {
            return [single]
        }
        // 容忍任意类型数组：把每个元素强转字符串。
        if var unkeyed = try? container.nestedUnkeyedContainer(forKey: key) {
            var result: [String] = []
            while !unkeyed.isAtEnd {
                if let s = try? unkeyed.decode(String.self), !s.isEmpty {
                    result.append(s)
                } else if let n = try? unkeyed.decode(Double.self) {
                    result.append(String(n))
                }
            }
            return result
        }
        return []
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

    private enum CodingKeys: String, CodingKey {
        case term, translated, gloss, detail
    }

    init(term: String, translated: String = "", gloss: String = "", detail: String = "") {
        self.term = term
        self.translated = translated
        self.gloss = gloss
        self.detail = detail
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        term = try c.decodeIfPresent(String.self, forKey: .term) ?? ""
        translated = try c.decodeIfPresent(String.self, forKey: .translated) ?? ""
        gloss = try c.decodeIfPresent(String.self, forKey: .gloss) ?? ""
        detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(term, forKey: .term)
        try c.encode(translated, forKey: .translated)
        try c.encode(gloss, forKey: .gloss)
        try c.encode(detail, forKey: .detail)
    }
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
