using System.Collections.Concurrent;

namespace TermLens.Windows;

public static class ExplanationCache
{
    private static readonly ConcurrentDictionary<string, CacheEntry> _cache = new();
    private const int MaxEntries = 200;

    public static bool TryGet(string key, out Explanation explanation)
    {
        if (_cache.TryGetValue(key, out var entry))
        {
            explanation = entry.Value;
            return true;
        }
        explanation = null!;
        return false;
    }

    public static void Set(string key, Explanation value)
    {
        if (_cache.Count >= MaxEntries)
        {
            // Evict oldest 20 entries
            var oldest = _cache.OrderBy(kv => kv.Value.Timestamp).Take(20).Select(kv => kv.Key).ToList();
            foreach (var k in oldest) _cache.TryRemove(k, out _);
        }
        _cache[key] = new CacheEntry { Value = value, Timestamp = DateTime.UtcNow };
    }

    public static void Clear() => _cache.Clear();

    public static int Count => _cache.Count;

    private struct CacheEntry
    {
        public Explanation Value;
        public DateTime Timestamp;
    }
}
