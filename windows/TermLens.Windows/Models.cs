using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json;

namespace TermLens.Windows;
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

public static class SettingsStore
{
    private static readonly string PathName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "TermLens", "settings.json");
    public static ProviderConfiguration Load()
    {
        try { return JsonSerializer.Deserialize<ProviderConfiguration>(File.ReadAllText(PathName)) ?? new(); }
        catch { return new(); }
    }
    public static void Save(ProviderConfiguration config)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(PathName)!);
        File.WriteAllText(PathName, JsonSerializer.Serialize(config, new JsonSerializerOptions { WriteIndented = true }));
    }
}
