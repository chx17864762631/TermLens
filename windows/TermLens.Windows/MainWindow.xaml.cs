using System.ComponentModel;
using System.Windows;

namespace TermLens.Windows;
public partial class MainWindow : Window
{
    public ProviderConfiguration Configuration { get; } = SettingsStore.Load();
    public MainWindow() { InitializeComponent(); DataContext = Configuration; ApiKeyBox.Password = Configuration.ApiKey; }
    private void ApiKeyChanged(object sender, RoutedEventArgs e) => Configuration.ApiKey = ApiKeyBox.Password;
    private void Save_Click(object sender, RoutedEventArgs e) { SettingsStore.Save(Configuration); Status.Text = "已保存"; }
    protected override void OnClosing(CancelEventArgs e) { e.Cancel = true; Hide(); }
}
