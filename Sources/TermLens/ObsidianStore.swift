import Foundation

enum ObsidianStoreError: LocalizedError {
    case vaultNotConfigured
    case vaultNotFound
    case cannotCreateNote

    var errorDescription: String? {
        switch self {
        case .vaultNotConfigured: return "请先在设置中选择 Obsidian 知识库。"
        case .vaultNotFound: return "找不到已配置的 Obsidian 知识库，请重新选择。"
        case .cannotCreateNote: return "无法在知识库中创建笔记。"
        }
    }
}

enum ObsidianStore {
    static func save(
        explanation: Explanation,
        selectedText: String,
        vaultPath: String,
        notesRoot: String,
        fileManager: FileManager = .default
    ) throws -> SaveOutcome {
        guard !vaultPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ObsidianStoreError.vaultNotConfigured
        }

        let vaultURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: vaultURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ObsidianStoreError.vaultNotFound
        }

        let notes = index(vaultURL: vaultURL, fileManager: fileManager)
        let lookupTerms = [explanation.title, selectedText] + explanation.aliases
        if let duplicate = exactMatch(for: lookupTerms, in: notes) {
            return .alreadyExists(duplicate)
        }

        let related = relatedNotes(for: explanation, in: notes)
        let root = sanitizePathComponent(notesRoot.isEmpty ? "TermLens" : notesRoot)
        let domain = sanitizePathComponent(explanation.domain.isEmpty ? "通识" : explanation.domain)
        let directory = vaultURL.appendingPathComponent(root, isDirectory: true)
            .appendingPathComponent(domain, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let filename = sanitizePathComponent(explanation.title.isEmpty ? selectedText : explanation.title)
        let destination = directory.appendingPathComponent(filename + ".md")
        if fileManager.fileExists(atPath: destination.path) {
            return .alreadyExists(IndexedNote(title: explanation.title, aliases: explanation.aliases, url: destination))
        }

        let markdown = renderMarkdown(
            explanation: explanation,
            selectedText: selectedText,
            related: related
        )
        do {
            try markdown.write(to: destination, atomically: true, encoding: .utf8)
        } catch {
            throw ObsidianStoreError.cannotCreateNote
        }
        Task { await KnowledgeRetriever.shared.invalidate(vaultPath: vaultPath) }
        return .created(destination, relatedCount: related.count)
    }

    /// 为「整段保存为笔记」检索相似的已有笔记（标题/别名/正文关键词命中）。
    /// 返回最多 5 条候选，按命中强度排序。
    static func findSimilarNotes(
        for text: String,
        knowledge: [RetrievedKnowledge],
        vaultPath: String,
        fileManager: FileManager = .default,
        limit: Int = 5
    ) -> [IndexedNote] {
        guard !vaultPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let vaultURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: vaultURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return []
        }

        let notes = index(vaultURL: vaultURL, fileManager: fileManager)
        // 提取原文中的实词作为匹配 token。
        let queryTokens = tokens(text).filter { $0.count >= 2 }
        let knownTitles = Set(knowledge.map { normalize($0.title) })

        struct ScoredNote {
            let note: IndexedNote
            let score: Int
        }
        let scored: [ScoredNote] = notes.compactMap { note in
            var score = 0
            let normalizedTitle = normalize(note.title)
            if knownTitles.contains(normalizedTitle) { score += 5 }
            for alias in note.aliases where knownTitles.contains(normalize(alias)) { score += 3 }
            let noteTokens = Set(tokens(note.title + " " + note.aliases.joined(separator: " ")))
            score += noteTokens.intersection(queryTokens).count
            // RAG 命中的笔记（按 relativePath 路径匹配）额外加权。
            if knowledge.contains(where: { normalize($0.title) == normalizedTitle }) { score += 2 }
            return score > 0 ? ScoredNote(note: note, score: score) : nil
        }
        return scored.sorted { $0.score > $1.score }.prefix(limit).map { $0.note }
    }

    /// 把整段原文保存为笔记。
    /// - 若 `into` 为 nil：在 `<Vault>/TermLens/笔记/` 下新建文件，文件名 `<日期-时间-首词>`。
    /// - 若 `into` 提供：在已有笔记末尾追加 `## TermLens 摘录（日期）` 段落。
    static func savePassage(
        text: String,
        passageSummary: String,
        translation: String,
        termBreakdown: [TermEntry],
        into existingNote: IndexedNote?,
        vaultPath: String,
        notesRoot: String,
        fileManager: FileManager = .default
    ) throws -> SaveOutcome {
        guard !vaultPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ObsidianStoreError.vaultNotConfigured
        }
        let vaultURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: vaultURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ObsidianStoreError.vaultNotFound
        }

        let markdown = renderPassageMarkdown(
            text: text,
            passageSummary: passageSummary,
            translation: translation,
            termBreakdown: termBreakdown
        )

        if let existingNote {
            return try appendPassage(
                to: existingNote.url,
                markdown: markdown,
                fileManager: fileManager
            )
        }

        let root = sanitizePathComponent(notesRoot.isEmpty ? "TermLens" : notesRoot)
        let directory = vaultURL.appendingPathComponent(root, isDirectory: true)
            .appendingPathComponent("笔记", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let stamp = formatter.string(from: Date())
        let firstWords = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let safeFirst = sanitizePathComponent(firstWords.isEmpty ? "passage" : firstWords)
        let filename = "\(stamp)-\(safeFirst)"
        let destination = directory.appendingPathComponent(filename + ".md")

        do {
            try markdown.write(to: destination, atomically: true, encoding: .utf8)
        } catch {
            throw ObsidianStoreError.cannotCreateNote
        }
        Task { await KnowledgeRetriever.shared.invalidate(vaultPath: vaultPath) }
        return .created(destination, relatedCount: 0)
    }

    private static func appendPassage(
        to noteURL: URL,
        markdown: String,
        fileManager: FileManager
    ) throws -> SaveOutcome {
        guard fileManager.fileExists(atPath: noteURL.path) else {
            throw ObsidianStoreError.cannotCreateNote
        }
        let existing = (try? String(contentsOf: noteURL, encoding: .utf8)) ?? ""
        let appended = existing + "\n\n" + markdown
        do {
            try appended.write(to: noteURL, atomically: true, encoding: .utf8)
        } catch {
            throw ObsidianStoreError.cannotCreateNote
        }
        return .alreadyExists(IndexedNote(
            title: noteURL.deletingPathExtension().lastPathComponent,
            aliases: [],
            url: noteURL
        ))
    }

    private static func renderPassageMarkdown(
        text: String,
        passageSummary: String,
        translation: String,
        termBreakdown: [TermEntry]
    ) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let date = formatter.string(from: Date())

        var sections: [String] = []
        sections.append("## TermLens 摘录（\(date)）")
        if !translation.isEmpty {
            sections.append("### 译文\n\n\(translation)")
        }
        if !passageSummary.isEmpty {
            sections.append("### 整段分析\n\n\(passageSummary)")
        }
        if !termBreakdown.isEmpty {
            let breakdown = termBreakdown.map { entry in
                let head = entry.translated.isEmpty || entry.translated == entry.term
                    ? entry.term
                    : "\(entry.term)（\(entry.translated)）"
                let detail = entry.detail.isEmpty ? "" : "\n  - 深入：\(entry.detail)"
                return "- **\(head)** — \(entry.gloss)\(detail)"
            }.joined(separator: "\n")
            sections.append("### 术语拆解\n\n\(breakdown)")
        }
        sections.append("### 原文\n\n> \(text.replacingOccurrences(of: "\n", with: "\n> "))")
        return sections.joined(separator: "\n\n") + "\n"
    }

    static func index(vaultURL: URL, fileManager: FileManager = .default) -> [IndexedNote] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
        guard let enumerator = fileManager.enumerator(
            at: vaultURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var notes: [IndexedNote] = []
        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "md" else { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { continue }

            let prefix = readPrefix(of: url)
            let frontmatter = parseFrontmatter(prefix)
            let title = frontmatter.title.isEmpty ? url.deletingPathExtension().lastPathComponent : frontmatter.title
            notes.append(IndexedNote(title: title, aliases: frontmatter.aliases, url: url))
        }
        return notes
    }

    private static func readPrefix(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 32_768) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: "&", with: "and")
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    static func exactMatch(for terms: [String], in notes: [IndexedNote]) -> IndexedNote? {
        let normalizedTerms = Set(terms.map(normalize).filter { !$0.isEmpty })
        guard !normalizedTerms.isEmpty else { return nil }
        return notes.first { note in
            let candidates = [note.title] + note.aliases
            if candidates.map(normalize).contains(where: normalizedTerms.contains) {
                return true
            }
            let candidateTokens = Set(candidates.flatMap(tokens))
            return !candidateTokens.isDisjoint(with: normalizedTerms)
        }
    }

    private static func tokens(_ value: String) -> [String] {
        value.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map(normalize)
            .filter { !$0.isEmpty }
    }

    private static func relatedNotes(for explanation: Explanation, in notes: [IndexedNote]) -> [IndexedNote] {
        var result: [IndexedNote] = []
        let concepts = explanation.relatedConcepts + explanation.keywords
        for concept in concepts {
            guard let match = exactMatch(for: [concept], in: notes),
                  normalize(match.title) != normalize(explanation.title),
                  !result.contains(where: { $0.url == match.url }) else { continue }
            result.append(match)
        }
        return Array(result.prefix(8))
    }

    private static func parseFrontmatter(_ text: String) -> (title: String, aliases: [String]) {
        guard text.hasPrefix("---"),
              let endRange = text.range(of: "\n---", range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex) else {
            return ("", [])
        }

        let block = String(text[text.startIndex..<endRange.lowerBound])
        var title = ""
        var aliases: [String] = []
        var readingAliasList = false

        for rawLine in block.components(separatedBy: .newlines).dropFirst() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("title:") {
                title = cleanYAMLValue(String(line.dropFirst("title:".count)))
                readingAliasList = false
            } else if line.hasPrefix("aliases:") || line.hasPrefix("alias:") {
                let separator = line.firstIndex(of: ":")!
                let value = cleanYAMLValue(String(line[line.index(after: separator)...]))
                aliases.append(contentsOf: parseInlineList(value))
                readingAliasList = true
            } else if readingAliasList, line.hasPrefix("-") {
                aliases.append(cleanYAMLValue(String(line.dropFirst())))
            } else if !line.isEmpty, !line.hasPrefix("#") {
                readingAliasList = false
            }
        }
        return (title, aliases.filter { !$0.isEmpty })
    }

    private static func parseInlineList(_ value: String) -> [String] {
        guard value.hasPrefix("["), value.hasSuffix("]") else {
            return value.isEmpty ? [] : [value]
        }
        return value.dropFirst().dropLast().split(separator: ",").map {
            cleanYAMLValue(String($0))
        }.filter { !$0.isEmpty }
    }

    private static func cleanYAMLValue(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    private static func renderMarkdown(
        explanation: Explanation,
        selectedText: String,
        related: [IndexedNote]
    ) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let date = formatter.string(from: Date())
        let aliases = Array(Set((explanation.aliases + (normalize(selectedText) == normalize(explanation.title) ? [] : [selectedText]))
            .filter { !$0.isEmpty }))
        let aliasJSON = jsonArray(aliases)
        let tags = (["TermLens/" + tagValue(explanation.domain)] + explanation.keywords.map(tagValue))
            .filter { !$0.isEmpty }
        let tagLines = tags.map { "  - \($0)" }.joined(separator: "\n")
        let relatedLines = related.isEmpty
            ? "- 暂无已存在的关联笔记"
            : related.map { "- \(wikiLink(for: $0))" }.joined(separator: "\n")

        return """
        ---
        title: \(yamlQuoted(explanation.title))
        aliases: \(aliasJSON)
        tags:
        \(tagLines)
        domain: \(yamlQuoted(explanation.domain))
        source: TermLens
        created: \(date)
        ---

        # \(explanation.title)

        > \(explanation.oneLine)

        ## 它是什么

        \(explanation.definition)

        ## 为什么重要

        \(emptyFallback(explanation.whyItMatters))

        ## 当前语境

        \(emptyFallback(explanation.inContext))

        ## 例子

        \(emptyFallback(explanation.example))

        ## 关联知识

        \(relatedLines)

        ---
        由 TermLens 保存。原始选中文本：\(selectedText)
        """ + "\n"
    }

    private static func jsonArray(_ values: [String]) -> String {
        guard let data = try? JSONEncoder().encode(values),
              let string = String(data: data, encoding: .utf8) else { return "[]" }
        return string
    }

    private static func wikiLink(for note: IndexedNote) -> String {
        let filename = note.url.deletingPathExtension().lastPathComponent
        if normalize(filename) == normalize(note.title) {
            return "[[\(filename)]]"
        }
        return "[[\(filename)|\(note.title)]]"
    }

    private static func yamlQuoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func tagValue(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "#", with: "")
    }

    private static func sanitizePathComponent(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let parts = value.components(separatedBy: forbidden).filter { !$0.isEmpty }
        let result = parts.joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return String((result.isEmpty ? "未命名" : result).prefix(120))
    }

    private static func emptyFallback(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "暂无补充。" : value
    }
}
