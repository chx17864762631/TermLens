import Foundation

struct RetrievedKnowledge: Equatable, Sendable {
    let title: String
    let relativePath: String
    let snippet: String
    let score: Float
}

actor KnowledgeRetriever {
    static let shared = KnowledgeRetriever()

    private struct IndexedDocument {
        let title: String
        let relativePath: String
        let content: String
        let normalizedContent: String
        let vector: SparseVector
    }

    private struct SparseVector {
        let values: [Int: Float]
        let norm: Float
    }

    private var cachedVaultPath = ""
    private var documents: [IndexedDocument] = []
    private var buildingVaultPath: String?

    func prewarm(vaultPath: String) {
        guard !vaultPath.isEmpty else { return }
        startBuildIfNeeded(vaultPath: vaultPath)
    }

    func invalidate(vaultPath: String? = nil) {
        if vaultPath == nil || vaultPath == cachedVaultPath {
            cachedVaultPath = ""
            documents = []
            buildingVaultPath = nil
            if let vaultPath, !vaultPath.isEmpty {
                startBuildIfNeeded(vaultPath: vaultPath)
            }
        }
    }

    func retrieve(
        selectedText: String,
        surroundingText: String,
        vaultPath: String,
        limit: Int = 3
    ) -> [RetrievedKnowledge] {
        guard !vaultPath.isEmpty else { return [] }
        if cachedVaultPath != vaultPath || documents.isEmpty {
            startBuildIfNeeded(vaultPath: vaultPath)
            return Self.quickRetrieve(
                selectedText: selectedText,
                surroundingText: surroundingText,
                vaultPath: vaultPath,
                limit: limit
            )
        }

        return Self.rank(
            documents: documents,
            selectedText: selectedText,
            surroundingText: surroundingText,
            limit: limit
        )
    }

    private func startBuildIfNeeded(vaultPath: String) {
        guard cachedVaultPath != vaultPath || documents.isEmpty else { return }
        guard buildingVaultPath != vaultPath else { return }
        buildingVaultPath = vaultPath

        Task.detached(priority: .utility) {
            let built = Self.buildIndex(vaultPath: vaultPath)
            await self.finishBuild(documents: built, vaultPath: vaultPath)
        }
    }

    private func finishBuild(documents: [IndexedDocument], vaultPath: String) {
        guard buildingVaultPath == vaultPath else { return }
        self.documents = documents
        cachedVaultPath = vaultPath
        buildingVaultPath = nil
    }

    private nonisolated static func rank(
        documents: [IndexedDocument],
        selectedText: String,
        surroundingText: String,
        limit: Int
    ) -> [RetrievedKnowledge] {

        let queryText = Array(repeating: selectedText, count: 5).joined(separator: " ")
            + " " + String(surroundingText.prefix(1_500))
        let queryVector = vectorize(queryText)
        guard queryVector.norm > 0 else { return [] }
        let normalizedSelected = normalize(selectedText)

        return documents.compactMap { document -> RetrievedKnowledge? in
            var score = cosine(queryVector, document.vector)
            if !normalizedSelected.isEmpty {
                let normalizedTitle = normalize(document.title)
                if normalizedTitle == normalizedSelected {
                    score += 1.2
                } else if normalizedTitle.contains(normalizedSelected) {
                    score += 0.9
                } else if document.normalizedContent.contains(normalizedSelected) {
                    score += 0.35
                }
            }
            guard score >= 0.08 else { return nil }
            return RetrievedKnowledge(
                title: document.title,
                relativePath: document.relativePath,
                snippet: snippet(
                    from: document.content,
                    around: selectedText,
                    fallbackTerms: surroundingText
                ),
                score: score
            )
        }
        .sorted { $0.score > $1.score }
        .prefix(limit)
        .map { $0 }
    }

    private nonisolated static func buildIndex(vaultPath: String) -> [IndexedDocument] {
        let vaultURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: vaultURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var indexed: [IndexedDocument] = []
        indexed.reserveCapacity(512)

        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "md",
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let content = readPrefix(url, byteLimit: 8_192),
                  !content.isEmpty else { continue }

            let filename = url.deletingPathExtension().lastPathComponent
            let title = firstHeading(in: content) ?? filename
            let relativePath = url.path.replacingOccurrences(of: vaultURL.path + "/", with: "")
            let weighted = Array(repeating: title, count: 6).joined(separator: " ") + " " + content
            indexed.append(IndexedDocument(
                title: title,
                relativePath: relativePath,
                content: content,
                normalizedContent: normalize(title + " " + content),
                vector: vectorize(weighted)
            ))
        }

        return indexed
    }

    private nonisolated static func quickRetrieve(
        selectedText: String,
        surroundingText: String,
        vaultPath: String,
        limit: Int
    ) -> [RetrievedKnowledge] {
        let vaultURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
        let normalizedSelected = normalize(selectedText)
        guard !normalizedSelected.isEmpty,
              let enumerator = FileManager.default.enumerator(
                at: vaultURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
              ) else { return [] }

        var matches: [RetrievedKnowledge] = []
        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "md" else { continue }
            let filename = url.deletingPathExtension().lastPathComponent
            let normalizedFilename = normalize(filename)
            guard normalizedFilename.contains(normalizedSelected),
                  let content = readPrefix(url, byteLimit: 8_192) else { continue }
            let title = firstHeading(in: content) ?? filename
            let relativePath = url.path.replacingOccurrences(of: vaultURL.path + "/", with: "")
            let exactBonus: Float = normalizedFilename == normalizedSelected ? 2 : 1
            matches.append(RetrievedKnowledge(
                title: title,
                relativePath: relativePath,
                snippet: snippet(from: content, around: selectedText, fallbackTerms: surroundingText),
                score: exactBonus + 1 / Float(max(1, normalizedFilename.count))
            ))
        }
        return matches.sorted { $0.score > $1.score }.prefix(limit).map { $0 }
    }

    private nonisolated static func vectorize(_ text: String) -> SparseVector {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
        var counts: [Int: Float] = [:]

        let tokens = folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        for token in tokens {
            counts[featureIndex("w:" + token), default: 0] += 2
        }

        let compact = Array(folded.unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .prefix(2_400))
        if compact.count >= 2 {
            for size in 2...3 where compact.count >= size {
                for start in 0...(compact.count - size) {
                    counts[featureIndex(scalars: compact[start..<(start + size)]), default: 0] += 1
                }
            }
        }

        var weighted: [Int: Float] = [:]
        var normSquared: Float = 0
        for (index, count) in counts {
            let value = 1 + log(count)
            weighted[index] = value
            normSquared += value * value
        }
        return SparseVector(values: weighted, norm: sqrt(normSquared))
    }

    private nonisolated static func cosine(_ lhs: SparseVector, _ rhs: SparseVector) -> Float {
        guard lhs.norm > 0, rhs.norm > 0 else { return 0 }
        let smaller = lhs.values.count <= rhs.values.count ? lhs.values : rhs.values
        let larger = lhs.values.count <= rhs.values.count ? rhs.values : lhs.values
        var dot: Float = 0
        for (index, value) in smaller {
            dot += value * (larger[index] ?? 0)
        }
        return dot / (lhs.norm * rhs.norm)
    }

    private nonisolated static func featureIndex(_ feature: String) -> Int {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in feature.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return Int(hash % 2_048)
    }

    private nonisolated static func featureIndex(scalars: ArraySlice<UnicodeScalar>) -> Int {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for scalar in scalars {
            var value = scalar.value
            for _ in 0..<4 {
                hash ^= UInt64(value & 0xFF)
                hash &*= 1_099_511_628_211
                value >>= 8
            }
        }
        return Int(hash % 2_048)
    }

    private nonisolated static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
            .lowercased()
    }

    private nonisolated static func firstHeading(in content: String) -> String? {
        content.components(separatedBy: .newlines).first { line in
            line.hasPrefix("# ")
        }.map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private nonisolated static func readPrefix(_ url: URL, byteLimit: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: byteLimit) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private nonisolated static func snippet(from content: String, around selected: String, fallbackTerms: String) -> String {
        let cleaned = content.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let searchTerms = [selected] + fallbackTerms
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }

        for term in searchTerms where !term.isEmpty {
            if let range = cleaned.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
                let nsText = cleaned as NSString
                let nsRange = NSRange(range, in: cleaned)
                let start = max(0, nsRange.location - 220)
                let end = min(nsText.length, nsRange.location + nsRange.length + 420)
                return nsText.substring(with: NSRange(location: start, length: end - start))
            }
        }
        return String(cleaned.prefix(640))
    }
}
