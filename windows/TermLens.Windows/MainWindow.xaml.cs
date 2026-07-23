using System.ComponentModel;
using System.IO;
using System.Windows;
using Forms = System.Windows.Forms;

namespace TermLens.Windows;

public partial class MainWindow : Window
{
    public ProviderConfiguration Configuration { get; } = SettingsStore.Config;

    public MainWindow()
    {
        InitializeComponent();
        DataContext = Configuration;
        ApiKeyBox.Password = Configuration.ApiKey;
        VaultPathBox.Text = SettingsStore.VaultPath;
        NotesRootBox.Text = SettingsStore.NotesRoot;
        UpdateVaultStatus();
    }

    private void ApiKeyChanged(object sender, RoutedEventArgs e) => Configuration.ApiKey = ApiKeyBox.Password;

    private void Save_Click(object sender, RoutedEventArgs e)
    {
        SettingsStore.VaultPath = VaultPathBox.Text.Trim();
        SettingsStore.NotesRoot = NotesRootBox.Text.Trim();
        SettingsStore.SaveAll();
        KnowledgeRetriever.Shared.Prewarm(SettingsStore.VaultPath);
        Status.Text = "配置已保存";
        UpdateVaultStatus();
    }

    private void BrowseVault(object sender, RoutedEventArgs e)
    {
        using var dialog = new Forms.FolderBrowserDialog
        {
            Description = "选择 Obsidian Vault 根目录",
            UseDescriptionForTitle = true
        };
        if (!string.IsNullOrEmpty(VaultPathBox.Text) && Directory.Exists(VaultPathBox.Text))
            dialog.SelectedPath = VaultPathBox.Text;

        if (dialog.ShowDialog() == Forms.DialogResult.OK)
        {
            VaultPathBox.Text = dialog.SelectedPath;
            SettingsStore.VaultPath = dialog.SelectedPath;
            KnowledgeRetriever.Shared.Prewarm(dialog.SelectedPath);
            UpdateVaultStatus();
        }
    }

    private void UpdateVaultStatus()
    {
        if (string.IsNullOrWhiteSpace(SettingsStore.VaultPath))
        {
            VaultStatus.Text = "未配置知识库（可选）";
            return;
        }
        if (Directory.Exists(SettingsStore.VaultPath))
        {
            var noteCount = ObsidianStore.Index(SettingsStore.VaultPath).Count;
            VaultStatus.Text = $"{noteCount} 篇笔记已索引";
        }
        else
        {
            VaultStatus.Text = "目录不存在";
        }
    }

    protected override void OnClosing(CancelEventArgs e) { e.Cancel = true; Hide(); }
}
