using System.ComponentModel;
using System.IO;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace TermLens.Windows;

// ========== Provider Config ==========

public sealed class ProviderConfiguration : INotifyPropertyChanged
{
    private string name = "OpenAI-compatible", baseUrl = "https://api.openai.com/v1", model = "", apiKey = "";
    public string Name { get => name; set => Set(ref name, value); }
    public string BaseUrl { get => baseUrl; set => Set(ref baseUrl, value); }
    public string Model { get => model; set => Set(ref model, value); }
    public string ApiKey { get => apiKey; set => Set(ref apiKey, value); }
    public event PropertyChangedEventHandler? PropertyChanged;
    private void Set(ref string target, string value, [CallerMemberName] string? field = null) { target = value; PropertyChanged?.Invoke(this, new(field)); }
}

// ========== Settings Store ==========

public static class SettingsStore
{
    private static readonly string DirPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "TermLens");
    private static readonly string ConfigPath = Path.Combine(DirPath, "settings.json");

    public static ProviderConfiguration Config { get; set; } = Load();
    public static string VaultPath { get; set; } = "";
    public static string NotesRoot { get; set; } = "TermLens";

    public static ProviderConfiguration Load()
    {
        try
        {
            if (!File.Exists(ConfigPath)) return new();
            var json = File.ReadAllText(ConfigPath);
            var cfg = JsonSerializer.Deserialize<PersistedSettings>(json);
            VaultPath = cfg?.VaultPath ?? "";
            NotesRoot = string.IsNullOrWhiteSpace(cfg?.NotesRoot) ? "TermLens" : cfg.NotesRoot!;
            return cfg?.Provider ?? new();
        }
        catch { return new(); }
    }

    public static void Save(ProviderConfiguration config)
    {
        Config = config;
        Directory.CreateDirectory(DirPath);
        var persisted = new PersistedSettings { Provider = config, VaultPath = VaultPath, NotesRoot = NotesRoot };
        File.WriteAllText(ConfigPath, JsonSerializer.Serialize(persisted, new JsonSerializerOptions { WriteIndented = true }));
    }

    public static void SaveAll()
    {
        Directory.CreateDirectory(DirPath);
        var persisted = new PersistedSettings { Provider = Config, VaultPath = VaultPath, NotesRoot = NotesRoot };
        File.WriteAllText(ConfigPath, JsonSerializer.Serialize(persisted, new JsonSerializerOptions { WriteIndented = true }));
    }

    private sealed class PersistedSettings
    {
        public ProviderConfiguration? Provider { get; set; }
        public string? VaultPath { get; set; }
        public string? NotesRoot { get; set; }
    }
}

// ========== Data Models (ported from macOS) ==========

public enum ExplanationMode { Term, Passage }

public enum ExplanationLoadState { Idle, Loading, Streaming, Loaded, Failed }

public enum SaveState { Idle, Saving, Saved, Duplicate, Failed }

public struct SelectionCapture
{
    public string Text { get; set; }
    public string SurroundingText { get; set; }
    public System.Drawing.Point MouseLocation { get; set; }
    public bool IsUrlOnly { get; set; }
}

public struct IndexedNote
{
    public string Title { get; set; }
    public List<string> Aliases { get; set; }
    public string Url { get; set; }
}

public struct RetrievedKnowledge
{
    public string Title { get; set; }
    public string RelativePath { get; set; }
    public string Snippet { get; set; }
    public float Score { get; set; }
}

public enum SaveOutcomeKind { Created, AlreadyExists }

public struct SaveOutcome
{
    public SaveOutcomeKind Kind { get; set; }
    public string Path { get; set; }
    public IndexedNote? ExistingNote { get; set; }
    public int RelatedCount { get; set; }
}

public sealed class TermEntry
{
    [JsonPropertyName("term")] public string Term { get; set; } = "";
    [JsonPropertyName("translated")] public string Translated { get; set; } = "";
    [JsonPropertyName("gloss")] public string Gloss { get; set; } = "";
    [JsonPropertyName("detail")] public string Detail { get; set; } = "";
    [JsonIgnore] public bool IsExpanded { get; set; }
    [JsonIgnore] public bool IsLoadingDetail { get; set; }
}

public sealed class Explanation
{
    [JsonPropertyName("title")] public string Title { get; set; } = "";
    [JsonPropertyName("aliases")] public List<string> Aliases { get; set; } = new();
    [JsonPropertyName("domain")] public string Domain { get; set; } = "";
    [JsonPropertyName("oneLine")] public string OneLine { get; set; } = "";
    [JsonPropertyName("definition")] public string Definition { get; set; } = "";
    [JsonPropertyName("whyItMatters")] public string WhyItMatters { get; set; } = "";
    [JsonPropertyName("inContext")] public string InContext { get; set; } = "";
    [JsonPropertyName("example")] public string Example { get; set; } = "";
    [JsonPropertyName("keywords")] public List<string> Keywords { get; set; } = new();
    [JsonPropertyName("relatedConcepts")] public List<string> RelatedConcepts { get; set; } = new();
    [JsonPropertyName("translation")] public string Translation { get; set; } = "";
    [JsonPropertyName("passageSummary")] public string PassageSummary { get; set; } = "";
    [JsonPropertyName("termBreakdown")] public List<TermEntry> TermBreakdown { get; set; } = new();
    [JsonPropertyName("textFallback")] public string TextFallback { get; set; } = "";

    public ExplanationMode Mode => TermBreakdown.Count == 0 && string.IsNullOrEmpty(PassageSummary) ? ExplanationMode.Term : ExplanationMode.Passage;

    public string CopyableText
    {
        get
        {
            var sections = new List<string> { Title, OneLine };
            if (!string.IsNullOrEmpty(Translation)) { sections.Add("译文"); sections.Add(Translation); }
            if (!string.IsNullOrEmpty(PassageSummary)) { sections.Add("整段分析"); sections.Add(PassageSummary); }
            if (TermBreakdown.Count > 0) sections.Add(string.Join("\n", TermBreakdown.Select(t => $"· {t.Term}{(string.IsNullOrEmpty(t.Translated) ? "" : $"（{t.Translated}）")} — {t.Gloss}")));
            if (!string.IsNullOrEmpty(Definition)) { sections.Add("它是什么"); sections.Add(Definition); }
            if (!string.IsNullOrEmpty(WhyItMatters)) { sections.Add("为什么重要"); sections.Add(WhyItMatters); }
            if (!string.IsNullOrEmpty(InContext)) { sections.Add("当前语境"); sections.Add(InContext); }
            if (!string.IsNullOrEmpty(Example)) { sections.Add("例子"); sections.Add(Example); }
            if (RelatedConcepts.Count > 0) sections.Add(string.Join("、", RelatedConcepts));
            return string.Join("\n\n", sections);
        }
    }

    public static Explanation Fallback(string source, string text) => new()
    {
        Title = source, Aliases = new(), Domain = "通识", OneLine = text,
        Definition = text, WhyItMatters = "", InContext = "", Example = ""
    };
}
