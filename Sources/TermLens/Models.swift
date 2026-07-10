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

    var copyableText: String {
        """
        \(title)
        \(oneLine)

        它是什么
        \(definition)

        为什么重要
        \(whyItMatters)

        当前语境
        \(inContext)

        例子
        \(example)

        相关概念
        \(relatedConcepts.joined(separator: "、"))
        """
    }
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
