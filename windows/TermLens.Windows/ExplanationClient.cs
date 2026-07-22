using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;

namespace TermLens.Windows;
public static class ExplanationClient
{
    public static async Task<string> ExplainAsync(string selected, ProviderConfiguration config)
    {
        var endpoint = config.BaseUrl.TrimEnd('/');
        if (!endpoint.EndsWith("/chat/completions", StringComparison.OrdinalIgnoreCase)) endpoint += "/chat/completions";
        var isPassage = selected.Length >= 40 || selected.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length >= 15;
        var instruction = isPassage
            ? "请先给出这段文字的简明译文（如主要为中文可略），再用要点拆解核心观点、术语、逻辑与值得注意的歧义。使用中文，简洁清晰。"
            : "请结合常见专业语境解释这个术语；若它有歧义，列出最可能的含义并说明判断依据。英文术语请给出中文翻译。使用中文，简洁清晰。";
        var payload = new { model = config.Model, messages = new[] { new { role = "system", content = "你是快速、严谨的跨学科术语解释器。" }, new { role = "user", content = $"{instruction}\n\n选中文字：\n{selected}" } }, max_tokens = isPassage ? 1400 : 640 };
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(60) };
        if (!string.IsNullOrWhiteSpace(config.ApiKey)) http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", config.ApiKey);
        using var response = await http.PostAsync(endpoint, new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json"));
        var raw = await response.Content.ReadAsStringAsync();
        if (!response.IsSuccessStatusCode) throw new InvalidOperationException($"Provider 返回 {(int)response.StatusCode}: {raw}");
        using var json = JsonDocument.Parse(raw);
        return json.RootElement.GetProperty("choices")[0].GetProperty("message").GetProperty("content").GetString()?.Trim() ?? "模型没有返回内容。";
    }
}
