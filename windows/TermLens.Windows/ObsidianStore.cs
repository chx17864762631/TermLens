using System.IO;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace TermLens.Windows;

public static class ObsidianStore
{
    public static SaveOutcome Save(
        Explanation explanation, string selectedText,
        string vaultPath, string notesRoot)
    {
        if (string.IsNullOrWhiteSpace(vaultPath))
            throw new InvalidOperationException("请先在设置中选择 Obsidian 知识库。");
        if (!Directory.Exists(vaultPath))
            throw new InvalidOperationException("找不到已配置的 Obsidian 知识库，请重新选择。");

        var root = SanitizePath(string.IsNullOrWhiteSpace(notesRoot) ? "TermLens" : notesRoot);
        var domain = SanitizePath(string.IsNullOrWhiteSpace(explanation.Domain) ? "通识" : explanation.Domain);
        var directory = Path.Combine(vaultPath, root, domain);
        var filename = SanitizePath(string.IsNullOrWhiteSpace(explanation.Title) ? selectedText : explanation.Title);
        var dest = Path.Combine(directory, filename + ".md");

        Log($"1 dest={dest}");
        if (File.Exists(dest))
        {
            Log($"1 already-exists, skipping");
            return new SaveOutcome { Kind = SaveOutcomeKind.AlreadyExists, Path = dest };
        }

        Log($"2 creating dir={directory}");
        Directory.CreateDirectory(directory);

        Log($"3 indexing notes from {Path.Combine(vaultPath, root)}");
        var notes = Directory.Exists(Path.Combine(vaultPath, root))
            ? Index(Path.Combine(vaultPath, root))
            : new List<IndexedNote>();
        Log($"4 notes count={notes.Count}");

        Log($"5 related notes");
        var related = RelatedNotes(explanation, notes);
        Log($"6 related count={related.Count}");

        Log($"7 render markdown (title={explanation.Title}, aliases={explanation.Aliases?.Count}, keywords={explanation.Keywords?.Count}, concepts={explanation.RelatedConcepts?.Count})");
        var markdown = RenderMarkdown(explanation, selectedText, related);
        Log($"8 markdown len={markdown.Length}");

        File.WriteAllText(dest, markdown, System.Text.Encoding.UTF8);
        KnowledgeRetriever.Shared.Invalidate(vaultPath);
        Log($"9 saved: {dest}");
        return new SaveOutcome { Kind = SaveOutcomeKind.Created, Path = dest, RelatedCount = related.Count };
    }

    private static void Log(string msg)
    {
        try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "termlens_popup.log"), $"{DateTime.Now:HH:mm:ss.fff} | ObsStore {msg}\n"); } catch { }
    }

    public static SaveOutcome SavePassage(
        string text, string passageSummary, string translation,
        List<TermEntry> termBreakdown, IndexedNote? existingNote,
        string vaultPath, string notesRoot)
    {
        if (string.IsNullOrWhiteSpace(vaultPath))
            throw new InvalidOperationException("请先在设置中选择 Obsidian 知识库。");
        if (!Directory.Exists(vaultPath))
            throw new InvalidOperationException("找不到已配置的 Obsidian 知识库，请重新选择。");

        var markdown = RenderPassageMarkdown(text, passageSummary, translation, termBreakdown);

        if (existingNote != null)
        {
            var existing = File.ReadAllText(existingNote.Value.Url, System.Text.Encoding.UTF8);
            File.WriteAllText(existingNote.Value.Url, existing + "\n\n" + markdown, System.Text.Encoding.UTF8);
            return new SaveOutcome { Kind = SaveOutcomeKind.AlreadyExists, ExistingNote = existingNote.Value };
        }

        var root = SanitizePath(string.IsNullOrWhiteSpace(notesRoot) ? "TermLens" : notesRoot);
        var directory = Path.Combine(vaultPath, root, "笔记");
        Directory.CreateDirectory(directory);

        var stamp = DateTime.Now.ToString("yyyy-MM-dd-HHmm");
        var firstWords = Regex.Split(text[..Math.Min(12, text.Length)].Trim(), @"[^a-zA-Z0-9一-鿿]+")
            .Where(w => w.Length > 0).DefaultIfEmpty("passage").First();
        var safeFirst = SanitizePath(firstWords);
        var dest = Path.Combine(directory, $"{stamp}-{safeFirst}.md");
        File.WriteAllText(dest, markdown, System.Text.Encoding.UTF8);
        KnowledgeRetriever.Shared.Invalidate(vaultPath);
        return new SaveOutcome { Kind = SaveOutcomeKind.Created, Path = dest, RelatedCount = 0 };
    }

    public static List<IndexedNote> FindSimilarNotes(
        string text, List<RetrievedKnowledge> knowledge, string vaultPath, int limit = 5)
    {
        if (string.IsNullOrWhiteSpace(vaultPath) || !Directory.Exists(vaultPath)) return new();
        var notes = Index(vaultPath);
        var queryTokens = Tokenize(text).Where(t => t.Length >= 2).ToHashSet();
        var knownTitles = knowledge.Select(k => Normalize(k.Title)).ToHashSet();

        return notes
            .Select(n =>
            {
                int score = 0;
                var nTitle = Normalize(n.Title);
                if (knownTitles.Contains(nTitle)) score += 5;
                foreach (var a in n.Aliases) if (knownTitles.Contains(Normalize(a))) score += 3;
                var noteTokens = Tokenize(n.Title + " " + string.Join(" ", n.Aliases)).ToHashSet();
                score += noteTokens.Intersect(queryTokens).Count();
                if (knowledge.Any(k => Normalize(k.Title) == nTitle)) score += 2;
                return (Note: n, Score: score);
            })
            .Where(x => x.Score > 0)
            .OrderByDescending(x => x.Score)
            .Take(limit)
            .Select(x => x.Note)
            .ToList();
    }

    // ===== Indexing =====

    public static List<IndexedNote> Index(string vaultPath)
    {
        var notes = new List<IndexedNote>();
        if (!Directory.Exists(vaultPath)) return notes;

        foreach (var file in Directory.EnumerateFiles(vaultPath, "*.md", SearchOption.AllDirectories))
        {
            try
            {
                var prefix = ReadPrefix(file, 32768);
                var fm = ParseFrontmatter(prefix);
                var title = string.IsNullOrEmpty(fm.Title) ? Path.GetFileNameWithoutExtension(file) : fm.Title;
                notes.Add(new IndexedNote { Title = title, Aliases = fm.Aliases, Url = file });
            }
            catch { /* skip */ }
        }
        return notes;
    }

    // ===== Dedup =====

    public static IndexedNote? ExactMatch(List<string> terms, List<IndexedNote> notes)
    {
        var normalizedTerms = terms.Where(t => t != null).Select(Normalize).Where(t => t.Length > 0).ToHashSet();
        if (normalizedTerms.Count == 0) return null;

        return notes.FirstOrDefault(n =>
        {
            var candidates = new[] { n.Title }.Concat(n.Aliases).Select(Normalize);
            return candidates.Any(normalizedTerms.Contains);
        });
    }

    // ===== Related Notes =====

    private static List<IndexedNote> RelatedNotes(Explanation explanation, List<IndexedNote> notes)
    {
        var result = new List<IndexedNote>();
        var concepts = (explanation.RelatedConcepts ?? new()).Concat(explanation.Keywords ?? new());
        foreach (var concept in concepts)
        {
            var match = ExactMatch(new List<string> { concept }, notes);
            if (match == null) continue;
            if (Normalize(match.Value.Title) == Normalize(explanation.Title)) continue;
            if (result.Any(r => r.Url == match.Value.Url)) continue;
            result.Add(match.Value);
        }
        return result.Take(8).ToList();
    }

    // ===== Frontmatter Parsing =====

    private static (string Title, List<string> Aliases) ParseFrontmatter(string text)
    {
        if (!text.StartsWith("---")) return ("", new());
        var endIdx = text.IndexOf("\n---", 3);
        if (endIdx < 0) return ("", new());

        var block = text[..endIdx];
        var title = "";
        var aliases = new List<string>();
        bool readingAliases = false;

        foreach (var rawLine in block.Split('\n').Skip(1))
        {
            var line = rawLine.Trim();
            if (line.StartsWith("title:"))
            {
                title = CleanYaml(line["title:".Length..]);
                readingAliases = false;
            }
            else if (line.StartsWith("aliases:") || line.StartsWith("alias:"))
            {
                var sep = line.IndexOf(':');
                var val = CleanYaml(line[(sep + 1)..]);
                aliases.AddRange(ParseInlineList(val));
                readingAliases = true;
            }
            else if (readingAliases && line.StartsWith("-"))
            {
                aliases.Add(CleanYaml(line[1..]));
            }
            else if (line.Length > 0 && !line.StartsWith("#"))
            {
                readingAliases = false;
            }
        }
        return (title, aliases.Where(a => a.Length > 0).ToList());
    }

    private static List<string> ParseInlineList(string val)
    {
        val = val.Trim();
        if (val.StartsWith("[") && val.EndsWith("]"))
            return val[1..^1].Split(',').Select(CleanYaml).Where(s => s.Length > 0).ToList();
        return val.Length > 0 ? new() { val } : new();
    }

    private static string CleanYaml(string val) =>
        val.Trim().Trim('"', '\'').Trim();

    // ===== Rendering =====

    private static string RenderMarkdown(Explanation ex, string selectedText, List<IndexedNote> related)
    {
        var date = DateTime.Now.ToString("yyyy-MM-dd");
        var aliases = (ex.Aliases ?? new())
            .Concat(Normalize(selectedText ?? "") == Normalize(ex.Title ?? "") ? Array.Empty<string>() : new[] { selectedText ?? "" })
            .Where(a => a.Length > 0).Distinct().ToList();
        var aliasJson = JsonSerializer.Serialize(aliases);
        var keywords = ex.Keywords ?? new();
        var tags = new[] { $"TermLens/{TagValue(ex.Domain ?? "通识")}" }.Concat(keywords.Select(TagValue)).Where(t => t.Length > 0);
        var tagLines = string.Join("\n", tags.Select(t => $"  - {t}"));
        var relatedLines = related.Count == 0
            ? "- 暂无已存在的关联笔记"
            : string.Join("\n", related.Select(WikiLink));

        return $$"""
            ---
            title: {{YamlQuote(ex.Title ?? "")}}
            aliases: {{aliasJson}}
            tags:
            {{tagLines}}
            domain: {{YamlQuote(ex.Domain ?? "")}}
            source: TermLens
            created: {{date}}
            ---

            # {{ex.Title}}

            > {{ex.OneLine}}

            ## 它是什么

            {{ex.Definition}}

            ## 为什么重要

            {{EmptyFallback(ex.WhyItMatters)}}

            ## 当前语境

            {{EmptyFallback(ex.InContext)}}

            ## 例子

            {{EmptyFallback(ex.Example)}}

            ## 关联知识

            {{relatedLines}}

            ---
            由 TermLens 保存。原始选中文本：{{selectedText}}
            """;
    }

    private static string RenderPassageMarkdown(string text, string summary, string translation, List<TermEntry> breakdown)
    {
        var date = DateTime.Now.ToString("yyyy-MM-dd");
        var sections = new List<string> { $"## TermLens 摘录（{date}）" };
        if (!string.IsNullOrEmpty(translation)) sections.Add($"### 译文\n\n{translation}");
        if (!string.IsNullOrEmpty(summary)) sections.Add($"### 整段分析\n\n{summary}");
        if (breakdown.Count > 0)
        {
            var items = breakdown.Select(e =>
            {
                var head = string.IsNullOrEmpty(e.Translated) || e.Translated == e.Term ? e.Term : $"{e.Term}（{e.Translated}）";
                var detail = string.IsNullOrEmpty(e.Detail) ? "" : $"\n  - 深入：{e.Detail}";
                return $"- **{head}** — {e.Gloss}{detail}";
            });
            sections.Add($"### 术语拆解\n\n{string.Join("\n", items)}");
        }
        sections.Add($"### 原文\n\n> {text.Replace("\n", "\n> ")}");
        return string.Join("\n\n", sections) + "\n";
    }

    // ===== Helpers =====

    private static string Normalize(string? v)
    {
        if (string.IsNullOrEmpty(v)) return "";
        var s = v.ToLowerInvariant().Normalize(System.Text.NormalizationForm.FormD);
        s = Regex.Replace(s, @"\p{Mn}", "");
        s = s.Replace("&", "and");
        return new string(s.Where(char.IsLetterOrDigit).ToArray());
    }

    private static List<string> Tokenize(string v) =>
        Regex.Split(v, @"[^a-zA-Z0-9一-鿿]+").Select(Normalize).Where(t => t.Length > 0).ToList();

    private static string SanitizePath(string v)
    {
        var forbidden = new HashSet<char>(Path.GetInvalidFileNameChars());
        var parts = v.Split(forbidden.ToArray()).Where(p => p.Length > 0);
        var result = string.Join("-", parts).Trim();
        return result.Length > 120 ? result[..120] : (result.Length == 0 ? "未命名" : result);
    }

    private static string YamlQuote(string v) =>
        "\"" + v.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";

    private static string TagValue(string? v) =>
        (v ?? "").Trim().Replace(" ", "-").Replace("#", "");

    private static string WikiLink(IndexedNote note)
    {
        var filename = Path.GetFileNameWithoutExtension(note.Url);
        return Normalize(filename) == Normalize(note.Title) ? $"[[{filename}]]" : $"[[{filename}|{note.Title}]]";
    }

    private static string EmptyFallback(string v) =>
        string.IsNullOrWhiteSpace(v) ? "暂无补充。" : v;

    private static string ReadPrefix(string path, int byteLimit)
    {
        try
        {
            using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            var buf = new byte[Math.Min(byteLimit, fs.Length)];
            fs.Read(buf, 0, buf.Length);
            return System.Text.Encoding.UTF8.GetString(buf);
        }
        catch { return ""; }
    }
}
