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
