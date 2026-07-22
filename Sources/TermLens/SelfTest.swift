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

        // JSON 后面跟着含花括号的解释文字，旧实现会把最后一个 } 算进来 → 解析失败。
        let trailingText = "{\"title\":\"FAU\",\"oneLine\":\"光纤阵列\"}\n\n补充说明：上述结构 { key: value } 仅供参考。"
        guard let trailingData = ExplanationClient.extractJSONObject(from: trailingText),
              let trailingObject = try? JSONSerialization.jsonObject(with: trailingData) as? [String: String] else {
            throw SelfTestError.failed("JSON extraction with trailing braces")
        }
        try expect(trailingObject["title"] == "FAU", "JSON extraction ignores trailing braces")

        // JSON 前面有解释文字，里面也带花括号。
        let leadingText = "好的，这是 JSON：{ ... } 请看：\n{\"title\":\"MRR\",\"oneLine\":\"月度经常性收入\"}"
        guard let leadingData = ExplanationClient.extractJSONObject(from: leadingText),
              let leadingObject = try? JSONSerialization.jsonObject(with: leadingData) as? [String: String] else {
            throw SelfTestError.failed("JSON extraction with leading braces")
        }
        try expect(leadingObject["title"] == "MRR", "JSON extraction skips leading braces")

        // JSON 字符串值里包含花括号，配平算法必须正确处理字符串边界。
        let stringWithBraces = "{\"title\":\"模板\",\"definition\":\"格式是 {name}/{value} 这种\"}"
        guard let bracesData = ExplanationClient.extractJSONObject(from: stringWithBraces),
              let bracesObject = try? JSONSerialization.jsonObject(with: bracesData) as? [String: String] else {
            throw SelfTestError.failed("JSON extraction with braces inside string")
        }
        try expect(bracesObject["title"] == "模板", "JSON extraction respects string boundaries")
        let partial = ExplanationClient.partialExplanation(
            from: "{\"title\":\"FAU 光纤阵列\",\"oneLine\":\"精密光纤耦合部件\",\"definition\":\"",
            mode: .term,
            fallbackTitle: "FAU"
        )
        try expect(partial?.title == "FAU 光纤阵列", "streamed title parsing")
        try expect(partial?.oneLine == "精密光纤耦合部件", "streamed first-visible content")
        try testLocalKnowledgeRetrieval()
        try testObsidianSave()
        try testEnglishDetection()
        try testModeDetection()
        try testPassageSave()
        try testTolerantDecoding()
    }

    /// 验证 Explanation/TermEntry 的容错解码：
    /// 模型漏字段、返回 null、类型不符都不应导致退化纯文本。
    private static func testTolerantDecoding() throws {
        // 1. term 模式只返回核心字段（漏掉 translation/aliases 等所有可选字段）。
        let minimal = "{\"title\":\"FAU\",\"oneLine\":\"光纤阵列\",\"definition\":\"硅光耦合部件\"}"
        guard let minimalData = minimal.data(using: .utf8),
              let minimalResult = try? JSONDecoder().decode(Explanation.self, from: minimalData) else {
            throw SelfTestError.failed("tolerant decode: minimal json failed")
        }
        try expect(minimalResult.title == "FAU", "tolerant decode: minimal title")
        try expect(minimalResult.translation == "", "tolerant decode: missing translation defaults to empty")
        try expect(minimalResult.aliases == [], "tolerant decode: missing aliases defaults to empty array")

        // 2. 模型把数组写成 null。
        let nullArrays = "{\"title\":\"MRR\",\"aliases\":null,\"keywords\":null,\"relatedConcepts\":null,\"oneLine\":\"月度经常性收入\"}"
        guard let nullData = nullArrays.data(using: .utf8),
              let nullResult = try? JSONDecoder().decode(Explanation.self, from: nullData) else {
            throw SelfTestError.failed("tolerant decode: null arrays failed")
        }
        try expect(nullResult.title == "MRR", "tolerant decode: null arrays title")
        try expect(nullResult.aliases == [], "tolerant decode: null aliases -> empty")
        try expect(nullResult.keywords == [], "tolerant decode: null keywords -> empty")

        // 3. passage 模式：termBreakdown 里某条术语漏掉 translated 字段。
        let passage = """
        {"title":"硅光","passageSummary":"讲硅光集成。","translation":"","termBreakdown":[
          {"term":"PIC","translated":"光子集成电路","gloss":"把光学器件集成在芯片上"},
          {"term":"CWDM","gloss":"粗波分复用"}
        ]}
        """
        guard let passageData = passage.data(using: .utf8),
              let passageResult = try? JSONDecoder().decode(Explanation.self, from: passageData) else {
            throw SelfTestError.failed("tolerant decode: passage with partial term failed")
        }
        try expect(passageResult.mode == .passage, "tolerant decode: passage mode detected")
        try expect(passageResult.termBreakdown.count == 2, "tolerant decode: termBreakdown count")
        try expect(passageResult.termBreakdown[1].translated == "", "tolerant decode: term missing translated defaults to empty")
        try expect(passageResult.termBreakdown[1].gloss == "粗波分复用", "tolerant decode: term gloss preserved")

        // 4. termBreakdown 整体为 null。
        let nullBreakdown = "{\"title\":\"X\",\"oneLine\":\"y\",\"termBreakdown\":null}"
        guard let nbData = nullBreakdown.data(using: .utf8),
              let nbResult = try? JSONDecoder().decode(Explanation.self, from: nbData) else {
            throw SelfTestError.failed("tolerant decode: null termBreakdown failed")
        }
        try expect(nbResult.termBreakdown == [], "tolerant decode: null termBreakdown -> empty")

        // 5. 模型返回的 relatedConcepts 是单字符串而非数组。
        let singleStringArray = "{\"title\":\"X\",\"oneLine\":\"y\",\"relatedConcepts\":\"单片概念\"}"
        guard let ssData = singleStringArray.data(using: .utf8),
              let ssResult = try? JSONDecoder().decode(Explanation.self, from: ssData) else {
            throw SelfTestError.failed("tolerant decode: single-string array failed")
        }
        try expect(ssResult.relatedConcepts == ["单片概念"], "tolerant decode: single string treated as one-element array")
    }

    private static func testEnglishDetection() throws {
        try expect(
            ExplanationClient.isMostlyEnglish("Machine learning models") == true,
            "english detection: pure english"
        )
        try expect(
            ExplanationClient.isMostlyEnglish("机器学习模型") == false,
            "english detection: pure chinese"
        )
        // 混合：拉丁字母占比应低于 0.6（中文为主）。
        try expect(
            ExplanationClient.isMostlyEnglish("LSTM 是一种 RNN，用于处理序列数据") == false,
            "english detection: mixed chinese-dominant"
        )
        try expect(
            ExplanationClient.isMostlyEnglish("The LSTM is a recurrent neural network") == true,
            "english detection: english sentence with acronym"
        )
    }

    private static func testModeDetection() throws {
        try expect(
            ExplanationClient.detectMode(text: "FAU") == .term,
            "mode detection: short term"
        )
        try expect(
            ExplanationClient.detectMode(text: "Recursive Neural Network") == .term,
            "mode detection: phrase below 40 chars"
        )
        // 长文本：字符数 >= 40。
        let longChinese = String(repeating: "硅光模块中的光纤阵列用于精密耦合。", count: 4)
        try expect(
            ExplanationClient.detectMode(text: longChinese) == .passage,
            "mode detection: long chinese passage"
        )
        // 长文本：词数 >= 15（即使字符数 < 40）。
        let fifteenWords = (0..<15).map { "word\($0)" }.joined(separator: " ")
        try expect(
            ExplanationClient.detectMode(text: fifteenWords) == .passage,
            "mode detection: 15 words triggers passage"
        )
    }

    private static func testPassageSave() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // 预先放一篇已有笔记，验证 findSimilarNotes 能命中、savePassage 能追加。
        try "---\ntitle: 光纤阵列\ntags: [光学]\n---\n# 光纤阵列\n\nFAU 用于硅光耦合。".write(
            to: root.appendingPathComponent("光纤阵列.md"), atomically: true, encoding: .utf8
        )

        let passage = "光纤阵列（FAU）是硅光模块中用于精密耦合的关键部件，其制造工艺涉及高精度切割与对位。"
        let candidates = ObsidianStore.findSimilarNotes(
            for: passage,
            knowledge: [],
            vaultPath: root.path
        )
        try expect(
            candidates.contains(where: { $0.title == "光纤阵列" }),
            "passage save: similar note discovery"
        )

        // 1) 新建独立笔记。
        let created = try ObsidianStore.savePassage(
            text: passage,
            passageSummary: "讲的是光纤阵列的作用与工艺。",
            translation: "",
            termBreakdown: [
                TermEntry(term: "FAU", translated: "光纤阵列单元", gloss: "Fiber Array Unit")
            ],
            into: nil,
            vaultPath: root.path,
            notesRoot: "TermLens"
        )
        guard case .created(let createdURL, _) = created else {
            throw SelfTestError.failed("passage save: new note creation")
        }
        try expect(
            createdURL.path.contains("TermLens/笔记/"),
            "passage save: new note location"
        )
        let newContent = try String(contentsOf: createdURL, encoding: .utf8)
        try expect(newContent.contains("## TermLens 摘录"), "passage save: new note header")
        try expect(newContent.contains("Fiber Array Unit"), "passage save: term breakdown persisted")
        try expect(newContent.contains(passage), "passage save: original text persisted")

        // 2) 追加到已有笔记。
        let existing = candidates.first { $0.title == "光纤阵列" }!
        let appended = try ObsidianStore.savePassage(
            text: passage,
            passageSummary: "第二次保存：再次摘录。",
            translation: "",
            termBreakdown: [],
            into: existing,
            vaultPath: root.path,
            notesRoot: "TermLens"
        )
        guard case .alreadyExists(let appendedNote) = appended else {
            throw SelfTestError.failed("passage save: append returns alreadyExists")
        }
        try expect(appendedNote.url == existing.url, "passage save: appended to same url")
        let appendedContent = try String(contentsOf: existing.url, encoding: .utf8)
        try expect(appendedContent.contains("FAU 用于硅光耦合"), "passage save: original content retained")
        try expect(appendedContent.contains("第二次保存"), "passage save: new excerpt appended")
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
