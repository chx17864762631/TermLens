using System.Windows;
using Forms = System.Windows.Forms;

namespace TermLens.Windows;

public partial class App : Application
{
    private Forms.NotifyIcon? tray;
    private MouseSelectionMonitor? monitor;
    private MainWindow? main;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        main = new MainWindow();
        main.Show();
        monitor = new MouseSelectionMonitor(async (text, point) => await OnSelectedAsync(text, point));
        monitor.Start();
        tray = new Forms.NotifyIcon {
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

    private async Task OnSelectedAsync(string text, System.Drawing.Point point)
    {
        if (main is null || text.Length == 0) return;
        var config = main.Configuration;
        if (string.IsNullOrWhiteSpace(config.Model) || string.IsNullOrWhiteSpace(config.BaseUrl)) return;
        var popup = new ExplanationPopup(point, text);
        popup.Show();
        try { popup.SetResult(await ExplanationClient.ExplainAsync(text, config)); }
        catch (Exception ex) { popup.SetError(ex.Message); }
    }

    protected override void OnExit(ExitEventArgs e)
    {
        monitor?.Dispose();
        if (tray is not null) { tray.Visible = false; tray.Dispose(); }
        base.OnExit(e);
    }
}
