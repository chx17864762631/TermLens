import AppKit
import Foundation

enum SelfTestError: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message): return message
        }
    }
}

enum SelfTest {
    static func run() throws {
        try expect(
            ExplanationClient.chatCompletionsURL(from: "https://api.example.com/v1/")?.absoluteString ==
            "https://api.example.com/v1/chat/completions",
            "chat endpoint completion"
        )
        try expect(ObsidianStore.normalize(" A.R.R. ") == "arr", "acronym normalization")
        try expect(
            !SelectionMonitor.isSelectionGesture(
                from: .zero,
                to: NSPoint(x: 1, y: 1),
                clickCount: 1,
                modifierFlags: []
            ),
            "ordinary clicks must not trigger selection"
        )
        try expect(
            SelectionMonitor.isSelectionGesture(
                from: .zero,
                to: NSPoint(x: 12, y: 0),
                clickCount: 1,
                modifierFlags: []
            ),
            "drag selection gesture"
        )
        try expect(
            SelectionMonitor.isSelectionGesture(
                from: .zero,
                to: .zero,
                clickCount: 2,
                modifierFlags: []
            ),
            "double-click selection gesture"
        )

        let raw = "结果如下：```json\n{\"title\":\"ARR\"}\n```"
        guard let data = ExplanationClient.extractJSONObject(from: raw),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: String] else {
            throw SelfTestError.failed("JSON extraction")
        }
        try expect(object["title"] == "ARR", "JSON content")
        let partial = ExplanationClient.partialExplanation(
            from: "{\"title\":\"FAU 光纤阵列\",\"oneLine\":\"精密光纤耦合部件\",\"definition\":\"",
            fallbackTitle: "FAU"
        )
        try expect(partial?.title == "FAU 光纤阵列", "streamed title parsing")
        try expect(partial?.oneLine == "精密光纤耦合部件", "streamed first-visible content")
        try testLocalKnowledgeRetrieval()
        try testObsidianSave()
    }

    private static func testLocalKnowledgeRetrieval() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "# FAU\n\nFAU（Fiber Array Unit）是硅光与光模块中的光纤阵列单元，用于光纤和光芯片之间的精密耦合。".write(
            to: root.appendingPathComponent("FAU.md"), atomically: true, encoding: .utf8
        )
        try "# Florida Atlantic University\n\nFAU 也可以指美国佛罗里达大西洋大学。".write(
            to: root.appendingPathComponent("University.md"), atomically: true, encoding: .utf8
        )

        let semaphore = DispatchSemaphore(value: 0)
        var results: [RetrievedKnowledge] = []
        Task {
            results = await KnowledgeRetriever.shared.retrieve(
                selectedText: "FAU",
                surroundingText: "第二层是高速连接器、FAU/MPO和精密结构件，越靠近NPO标准接口越要看样机适配。",
                vaultPath: root.path
            )
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + 5) == .success else {
            throw SelfTestError.failed("local RAG timeout")
        }
        try expect(results.first?.title == "FAU", "contextual local RAG ranking")
        try expect(results.first?.snippet.contains("光纤阵列单元") == true, "local RAG snippet")
    }

    private static func testObsidianSave() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "---\ntitle: SaaS\naliases: [\"Software as a Service\"]\n---\n# SaaS\n".write(
            to: root.appendingPathComponent("SaaS.md"), atomically: true, encoding: .utf8
        )

        let explanation = Explanation(
            title: "ARR",
            aliases: ["Annual Recurring Revenue", "年度经常性收入"],
            domain: "金融",
            oneLine: "订阅业务一年内可重复获得的经常性收入。",
            definition: "ARR 是月度经常性收入按年折算后的指标。",
            whyItMatters: "用于观察订阅业务的规模与增长。",
            inContext: "这里表示公司的订阅收入增长。",
            example: "MRR 为 100 万元时，ARR 约为 1200 万元。",
            keywords: ["SaaS", "订阅收入"],
            relatedConcepts: ["SaaS", "MRR"]
        )
        try expect(explanation.copyableText.contains("当前语境"), "copyable explanation text")

        let first = try ObsidianStore.save(
            explanation: explanation,
            selectedText: "ARR",
            vaultPath: root.path,
            notesRoot: "TermLens"
        )
        guard case .created(let url, let relatedCount) = first else {
            throw SelfTestError.failed("new note creation")
        }
        try expect(relatedCount == 1, "related-note discovery")
        try expect(url.path.contains("TermLens/金融/ARR.md"), "domain classification")
        let content = try String(contentsOf: url, encoding: .utf8)
        try expect(content.contains("[[SaaS]]"), "existing-note wikilink")

        let second = try ObsidianStore.save(
            explanation: explanation,
            selectedText: "Annual Recurring Revenue",
            vaultPath: root.path,
            notesRoot: "TermLens"
        )
        guard case .alreadyExists(let note) = second else {
            throw SelfTestError.failed("duplicate prevention")
        }
        try expect(note.title == "ARR", "duplicate target")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ name: String) throws {
        guard condition() else { throw SelfTestError.failed(name) }
    }
}
