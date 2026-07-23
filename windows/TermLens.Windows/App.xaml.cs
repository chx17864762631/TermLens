using System.Windows;
using Forms = System.Windows.Forms;

namespace TermLens.Windows;

public partial class App : System.Windows.Application
{
    private Forms.NotifyIcon? tray;
    private MouseSelectionMonitor? monitor;
    private MainWindow? main;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        main = new MainWindow();
        main.Show();
        monitor = new MouseSelectionMonitor(OnSelectedAsync);
        monitor.Start();
        tray = new Forms.NotifyIcon
        {
            Icon = System.Drawing.SystemIcons.Information, Text = "TermLens 正在后台运行", Visible = true,
            ContextMenuStrip = new Forms.ContextMenuStrip()
        };
        tray.ContextMenuStrip.Items.Add("打开设置", null, (_, _) => ShowSettings());
        tray.ContextMenuStrip.Items.Add("退出", null, (_, _) => Shutdown());
        tray.DoubleClick += (_, _) => ShowSettings();
    }

    private void ShowSettings()
    {
        if (main is null) return;
        main.Show(); main.WindowState = WindowState.Normal; main.Activate();
    }

    private static void LogStep(string msg)
    {
        try { System.IO.File.AppendAllText(System.IO.Path.Combine(System.IO.Path.GetTempPath(), "termlens_popup.log"), $"{DateTime.Now:HH:mm:ss.fff} | {msg}\n"); } catch { }
    }

    private async Task OnSelectedAsync(SelectionCapture capture)
    {
        if (main is null || string.IsNullOrEmpty(capture.Text))
        {
            LogStep($"Skip: main={main != null} textLen={capture.Text?.Length ?? 0}");
            return;
        }
        if (capture.IsUrlOnly)
        {
            LogStep("UrlOnly: showing URL warning popup");
            await Dispatcher.InvokeAsync(() =>
            {
                var popup = new ExplanationPopup(capture.MouseLocation, capture.Text, main.Configuration);
                popup.SetError("未能获取选中文本。该应用（如微信公众号）在复制时会追加文章链接代替原文。请尝试：\n\n1. 手动 Ctrl+C 复制文字后再选中\n2. 在浏览器中打开公众号文章后选词\n3. 使用其他文本应用测试取词功能");
                popup.Show();
            });
            return;
        }
        var config = main.Configuration;
        var hasModel = !string.IsNullOrWhiteSpace(config.Model);
        var hasUrl = !string.IsNullOrWhiteSpace(config.BaseUrl);
        LogStep($"Selected: len={capture.Text.Length} model={hasModel} url={hasUrl} pos=({capture.MouseLocation.X},{capture.MouseLocation.Y})");

        // Missing config: show popup with guidance
        if (!hasModel || !hasUrl)
        {
            LogStep("NoConfig: showing guidance popup");
            await Dispatcher.InvokeAsync(() =>
            {
                var popup = new ExplanationPopup(capture.MouseLocation, capture.Text, config);
                popup.SetError("请先在设置中填写模型名称和 Base URL，然后点击「保存配置」。");
                popup.Show();
            });
            return;
        }

        try
        {
            // Check cache
            var cacheKey = ExplanationClient.CacheKey(capture, config);
            if (ExplanationCache.TryGet(cacheKey, out var cached))
            {
                LogStep("Cache hit");
                await Dispatcher.InvokeAsync(() =>
                {
                    var popup = new ExplanationPopup(capture.MouseLocation, capture.Text, config);
                    popup.SetResult(cached);
                    WirePopupEvents(popup, capture);
                    popup.Show();
                });
                return;
            }

            // Retrieve knowledge from Obsidian vault
            var vaultPath = SettingsStore.VaultPath;
            var knowledge = string.IsNullOrEmpty(vaultPath)
                ? new List<RetrievedKnowledge>()
                : KnowledgeRetriever.Shared.Retrieve(capture.Text, capture.SurroundingText, vaultPath);

            // Create popup on UI thread
            ExplanationPopup? popupRef = null;
            await Dispatcher.InvokeAsync(() =>
            {
                LogStep("Creating popup");
                var popup = new ExplanationPopup(capture.MouseLocation, capture.Text, config);
                popupRef = popup;
                WirePopupEvents(popup, capture);
                popup.Show();
                LogStep("Popup shown");
            });

            if (popupRef == null) { LogStep("Popup ref null"); return; }

            LogStep("Calling AI...");
            var explanation = await ExplanationClient.ExplainAsync(capture, config, knowledge,
                onPartial: partial => Dispatcher.InvokeAsync(() => popupRef.UpdatePartial(partial)));
            ExplanationCache.Set(cacheKey, explanation);
            await Dispatcher.InvokeAsync(() => popupRef.SetResult(explanation));
            LogStep("AI result set");
        }
        catch (Exception ex)
        {
            LogStep($"Error: {ex.Message}");
            await Dispatcher.InvokeAsync(() =>
            {
                var popup = new ExplanationPopup(capture.MouseLocation, capture.Text, config);
                popup.SetError($"取词或解释失败：{ex.Message}");
                popup.Show();
            });
        }
    }

    private void WirePopupEvents(ExplanationPopup popup, SelectionCapture capture)
    {
        popup.SaveRequested += ex =>
        {
            try
            {
                LogStep($"Save: title={ex.Title} vault={SettingsStore.VaultPath} root={SettingsStore.NotesRoot}");
                var outcome = ObsidianStore.Save(ex, capture.Text, SettingsStore.VaultPath, SettingsStore.NotesRoot);
                LogStep($"Save: outcome={outcome.Kind} path={outcome.Path}");
                if (outcome.Kind == SaveOutcomeKind.AlreadyExists)
                    popup.ShowSaveStatus("笔记已存在", true);
                else
                    popup.ShowSaveStatus("已保存到 Obsidian", true);
            }
            catch (Exception saveEx)
            {
                LogStep($"Save: error={saveEx.Message}");
                popup.ShowSaveStatus(saveEx.Message, false);
            }
        };

        popup.RelatedConceptClicked += concept =>
        {
            _ = Dispatcher.InvokeAsync(async () =>
            {
                var subCapture = new SelectionCapture
                {
                    Text = concept,
                    SurroundingText = capture.SurroundingText,
                    MouseLocation = capture.MouseLocation
                };
                await OnSelectedAsync(subCapture);
            });
        };

        popup.DeepExplainRequested += (term, parentExplanation) =>
        {
            _ = Task.Run(async () =>
            {
                var config = main?.Configuration;
                if (config == null) return;
                var vaultPath = SettingsStore.VaultPath;
                var knowledge = string.IsNullOrEmpty(vaultPath)
                    ? new List<RetrievedKnowledge>()
                    : KnowledgeRetriever.Shared.Retrieve(term, capture.SurroundingText, vaultPath);
                try
                {
                    var detail = await ExplanationClient.DeepExplainAsync(term, capture.Text, knowledge, config);
                    await Dispatcher.InvokeAsync(() =>
                    {
                        var subPopup = new ExplanationPopup(capture.MouseLocation, term, config);
                        subPopup.SetResult(new Explanation
                        {
                            Title = term, Domain = parentExplanation.Domain,
                            OneLine = detail, Definition = detail, WhyItMatters = "", InContext = "",
                            Example = ""
                        });
                        subPopup.Show();
                    });
                }
                catch { /* deep explain fails silently */ }
            });
        };
    }

    protected override void OnExit(ExitEventArgs e)
    {
        monitor?.Dispose();
        if (tray is not null) { tray.Visible = false; tray.Dispose(); }
        base.OnExit(e);
    }
}
