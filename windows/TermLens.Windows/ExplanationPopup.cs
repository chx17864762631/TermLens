using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace TermLens.Windows;
public sealed class ExplanationPopup : Window
{
    private readonly TextBlock status = new() { Text = "正在解释…", Foreground = Brushes.Gray, TextWrapping = TextWrapping.Wrap };
    private readonly TextBox body = new() { IsReadOnly = true, TextWrapping = TextWrapping.Wrap, BorderThickness = new Thickness(0), Background = Brushes.Transparent, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    private readonly string selected;
    public ExplanationPopup(System.Drawing.Point point, string text)
    {
        selected = text; Width = 460; Height = 360; Left = point.X + 12; Top = point.Y + 18;
        WindowStyle = WindowStyle.ToolWindow; Topmost = true; ShowInTaskbar = false; Title = "TermLens";
        var panel = new StackPanel { Margin = new Thickness(18) };
        panel.Children.Add(new TextBlock { Text = text.Length > 80 ? text[..80] + "…" : text, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        panel.Children.Add(status); panel.Children.Add(body);
        var copy = new Button { Content = "复制", HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 8, 0, 0) };
        copy.Click += (_, _) => Clipboard.SetText(body.Text); panel.Children.Add(copy); Content = panel;
    }
    public void SetResult(string text) { status.Text = ""; body.Text = text; }
    public void SetError(string error) { status.Text = "请求失败"; body.Text = error; }
}
