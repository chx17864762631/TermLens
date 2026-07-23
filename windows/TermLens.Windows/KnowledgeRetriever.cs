using System.Collections.Concurrent;
using System.IO;
using System.Text.RegularExpressions;

namespace TermLens.Windows;

public class KnowledgeRetriever
{
    public static KnowledgeRetriever Shared { get; } = new();

    private struct IndexedDocument
    {
        public string Title, RelativePath, Content, NormalizedContent;
        public SparseVector Vector;
    }

    private struct SparseVector
    {
        public Dictionary<int, float> Values;
        public float Norm;
    }

    private string _cachedVaultPath = "";
    private List<IndexedDocument> _documents = new();
    private string? _buildingVaultPath;
    private readonly object _lock = new();

    public void Prewarm(string vaultPath)
    {
        if (string.IsNullOrEmpty(vaultPath)) return;
        StartBuildIfNeeded(vaultPath);
    }

    public void Invalidate(string? vaultPath = null)
    {
        lock (_lock)
        {
            if (vaultPath == null || vaultPath == _cachedVaultPath)
            {
                _cachedVaultPath = "";
                _documents = new();
                _buildingVaultPath = null;
                if (vaultPath != null && vaultPath.Length > 0)
                    StartBuildIfNeeded(vaultPath);
            }
        }
    }

    public List<RetrievedKnowledge> Retrieve(string selectedText, string surroundingText, string vaultPath, int limit = 3)
    {
        if (string.IsNullOrEmpty(vaultPath)) return new();
        lock (_lock)
        {
            if (_cachedVaultPath != vaultPath || _documents.Count == 0)
            {
                StartBuildIfNeeded(vaultPath);
                return QuickRetrieve(selectedText, surroundingText, vaultPath, limit);
            }
            return Rank(_documents, selectedText, surroundingText, limit);
        }
    }

    private void StartBuildIfNeeded(string vaultPath)
    {
        if (_cachedVaultPath == vaultPath && _documents.Count > 0) return;
        if (_buildingVaultPath == vaultPath) return;
        _buildingVaultPath = vaultPath;

        ThreadPool.QueueUserWorkItem(_ =>
        {
            var built = BuildIndex(vaultPath);
            lock (_lock)
            {
                if (_buildingVaultPath == vaultPath)
                {
                    _documents = built;
                    _cachedVaultPath = vaultPath;
                    _buildingVaultPath = null;
                }
            }
        });
    }

    // ===== Ranking =====

    private static List<RetrievedKnowledge> Rank(List<IndexedDocument> documents, string selectedText, string surroundingText, int limit)
    {
        var queryText = string.Concat(Enumerable.Repeat(selectedText + " ", 5)) + surroundingText[..Math.Min(1500, surroundingText.Length)];
        var queryVector = Vectorize(queryText);
        if (queryVector.Norm <= 0) return new();

        var normalizedSelected = Normalize(selectedText);
        return documents
            .Select(doc =>
            {
                var score = Cosine(queryVector, doc.Vector);
                if (!string.IsNullOrEmpty(normalizedSelected))
                {
                    var nt = Normalize(doc.Title);
                    if (nt == normalizedSelected) score += 1.2f;
                    else if (nt.Contains(normalizedSelected)) score += 0.9f;
                    else if (doc.NormalizedContent.Contains(normalizedSelected)) score += 0.35f;
                }
                if (score < 0.08f) return (RetrievedKnowledge?)null;
                return new RetrievedKnowledge
                {
                    Title = doc.Title, RelativePath = doc.RelativePath,
                    Snippet = Snippet(doc.Content, selectedText, surroundingText), Score = score
                };
            })
            .Where(r => r.HasValue)
            .Select(r => r!.Value)
            .OrderByDescending(r => r.Score)
            .Take(limit)
            .ToList();
    }

    // ===== Index Building =====

    private static List<IndexedDocument> BuildIndex(string vaultPath)
    {
        var docs = new List<IndexedDocument>();
        if (!Directory.Exists(vaultPath)) return docs;

        foreach (var file in Directory.EnumerateFiles(vaultPath, "*.md", SearchOption.AllDirectories))
        {
            try
            {
                var content = ReadPrefix(file, 8192);
                if (string.IsNullOrEmpty(content)) continue;

                var filename = Path.GetFileNameWithoutExtension(file);
                var title = FirstHeading(content) ?? filename;
                var relPath = file[(vaultPath.Length + 1)..];
                var weighted = string.Concat(Enumerable.Repeat(title + " ", 6)) + content;

                docs.Add(new IndexedDocument
                {
                    Title = title, RelativePath = relPath,
                    Content = content, NormalizedContent = Normalize(title + " " + content),
                    Vector = Vectorize(weighted)
                });
            }
            catch { /* skip invalid files */ }
        }
        return docs;
    }

    private static List<RetrievedKnowledge> QuickRetrieve(string selectedText, string surroundingText, string vaultPath, int limit)
    {
        var normalizedSelected = Normalize(selectedText);
        if (string.IsNullOrEmpty(normalizedSelected) || !Directory.Exists(vaultPath)) return new();

        var matches = new List<RetrievedKnowledge>();
        foreach (var file in Directory.EnumerateFiles(vaultPath, "*.md", SearchOption.AllDirectories))
        {
            var filename = Path.GetFileNameWithoutExtension(file);
            var normalizedFilename = Normalize(filename);
            if (!normalizedFilename.Contains(normalizedSelected)) continue;

            var content = ReadPrefix(file, 8192);
            if (string.IsNullOrEmpty(content)) continue;

            var title = FirstHeading(content) ?? filename;
            var relPath = file[(vaultPath.Length + 1)..];
            var exactBonus = normalizedFilename == normalizedSelected ? 2f : 1f;
            matches.Add(new RetrievedKnowledge
            {
                Title = title, RelativePath = relPath,
                Snippet = Snippet(content, selectedText, surroundingText),
                Score = exactBonus + 1f / Math.Max(1, normalizedFilename.Length)
            });
        }
        return matches.OrderByDescending(m => m.Score).Take(limit).ToList();
    }

    // ===== Vectorization =====

    private static SparseVector Vectorize(string text)
    {
        var folded = text.ToLowerInvariant();
        // Remove diacritics
        folded = folded.Normalize(System.Text.NormalizationForm.FormD);
        folded = Regex.Replace(folded, @"\p{Mn}", "");

        var counts = new Dictionary<int, float>();
        var tokens = Regex.Split(folded, @"[^a-zA-Z0-9一-鿿㐀-䶿]+")
            .Where(t => t.Length > 0);

        foreach (var token in tokens)
            counts[FeatureIndex("w:" + token)] = counts.GetValueOrDefault(FeatureIndex("w:" + token)) + 2;

        // Character n-grams (2-3 chars) for CJK support
        var compact = new string(folded.Where(c => char.IsLetterOrDigit(c) || (c >= 0x4e00 && c <= 0x9fff)).Take(2400).ToArray());
        if (compact.Length >= 2)
        {
            for (int size = 2; size <= 3; size++)
            {
                if (compact.Length < size) continue;
                for (int start = 0; start <= compact.Length - size; start++)
                    counts[FeatureIndex(compact[start..(start + size)])] = counts.GetValueOrDefault(FeatureIndex(compact[start..(start + size)])) + 1;
            }
        }

        var weighted = new Dictionary<int, float>();
        float normSquared = 0;
        foreach (var (index, count) in counts)
        {
            var value = 1f + MathF.Log(count);
            weighted[index] = value;
            normSquared += value * value;
        }
        return new SparseVector { Values = weighted, Norm = MathF.Sqrt(normSquared) };
    }

    private static float Cosine(SparseVector a, SparseVector b)
    {
        if (a.Norm <= 0 || b.Norm <= 0) return 0;
        var smaller = a.Values.Count <= b.Values.Count ? a.Values : b.Values;
        var larger = a.Values.Count <= b.Values.Count ? b.Values : a.Values;
        float dot = 0;
        foreach (var (index, value) in smaller)
            dot += value * larger.GetValueOrDefault(index);
        return dot / (a.Norm * b.Norm);
    }

    private static int FeatureIndex(string feature)
    {
        ulong hash = 14695981039346656037;
        foreach (var b in System.Text.Encoding.UTF8.GetBytes(feature))
        {
            hash ^= b;
            hash *= 1099511628211;
        }
        return (int)(hash % 2048);
    }

    private static int FeatureIndex(ReadOnlySpan<char> scalars)
    {
        ulong hash = 14695981039346656037;
        foreach (var ch in scalars)
        {
            uint value = ch;
            for (int i = 0; i < 4; i++)
            {
                hash ^= value & 0xFF;
                hash *= 1099511628211;
                value >>= 8;
            }
        }
        return (int)(hash % 2048);
    }

    // ===== Text Helpers =====

    private static string Normalize(string text)
    {
        var s = text.ToLowerInvariant().Normalize(System.Text.NormalizationForm.FormD);
        s = Regex.Replace(s, @"\p{Mn}", "");
        return new string(s.Where(char.IsLetterOrDigit).ToArray());
    }

    private static string? FirstHeading(string content)
    {
        var line = content.Split('\n').FirstOrDefault(l => l.StartsWith("# "));
        return line != null ? line[2..].Trim() : null;
    }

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

    private static string Snippet(string content, string selected, string fallback)
    {
        var cleaned = Regex.Replace(content, @"\s+", " ").Trim();
        var searchTerms = new[] { selected }.Concat(
            Regex.Split(fallback, @"[^a-zA-Z0-9一-鿿]+")
        ).Where(t => t.Length >= 2);

        foreach (var term in searchTerms.Where(t => t.Length > 0))
        {
            var idx = cleaned.IndexOf(term, StringComparison.OrdinalIgnoreCase);
            if (idx >= 0)
            {
                var start = Math.Max(0, idx - 220);
                var end = Math.Min(cleaned.Length, idx + term.Length + 420);
                return cleaned[start..end];
            }
        }
        return cleaned.Length > 640 ? cleaned[..640] : cleaned;
    }
}
