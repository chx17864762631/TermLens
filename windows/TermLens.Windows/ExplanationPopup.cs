using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using WinForms = System.Windows.Forms;

namespace TermLens.Windows;

public sealed class ExplanationPopup : Window
{
    private readonly StackPanel _mainPanel;
    private readonly StackPanel _contentArea;
    private readonly TextBlock _status;
    private readonly TextBlock _titleBlock;
    private readonly StackPanel _translationBar;
    private readonly TextBlock _translationText;
    private readonly Button _saveBtn;
    private readonly TextBlock _saveStatus;

    private readonly string _selectedText;
    private Explanation? _currentExplanation;
    private readonly ProviderConfiguration _config;

    public event Action<Explanation>? SaveRequested;
    public event Action<string>? RelatedConceptClicked;
    public event Action<string, Explanation>? DeepExplainRequested;

    public ExplanationPopup(Point point, string text, ProviderConfiguration config)
    {
        _selectedText = text;
        _config = config;

        Width = 460; Height = 500;
        WindowStartupLocation = WindowStartupLocation.Manual;
        ShowActivated = false;
        WindowStyle = WindowStyle.ToolWindow; Topmost = true; ShowInTaskbar = false;

        // Convert mouse screen-pixel coordinates to WPF device-independent units (DIP)
        // The low-level mouse hook returns screen pixels, but WPF Left/Top are in DIP (1/96 inch).
        // On high-DPI displays this mismatch causes the popup to appear off-screen.
        using var g = System.Drawing.Graphics.FromHwnd(IntPtr.Zero);
        var dpiScaleX = g.DpiX / 96.0;
        var dpiScaleY = g.DpiY / 96.0;
        var wpfX = point.X / dpiScaleX;
        var wpfY = point.Y / dpiScaleY;

        // Clamp to WPF work area (already in DIP)
        var workArea = System.Windows.SystemParameters.WorkArea;
        Left = Math.Min(wpfX + 12, workArea.Right - Width - 8);
        Top = Math.Min(wpfY + 18, workArea.Bottom - Height - 8);
        if (Left < workArea.Left) Left = workArea.Left + 4;
        if (Top < workArea.Top) Top = workArea.Top + 4;
        Title = "TermLens";
        Background = new SolidColorBrush(Color.FromRgb(0xFA, 0xFA, 0xFA));
        FontFamily = new FontFamily("Microsoft YaHei, Segoe UI, sans-serif");

        _mainPanel = new StackPanel { Margin = new Thickness(0) };
        Content = new ScrollViewer
        {
            Content = _mainPanel,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Padding = new Thickness(0)
        };

        // Translation bar (collapsed by default)
        _translationBar = new StackPanel
        {
            Background = new SolidColorBrush(Color.FromRgb(0xEE, 0xF2, 0xFF)),
            Visibility = Visibility.Collapsed
        };
        _translationBar.Children.Add(new TextBlock
        {
            Text = "译文", FontSize = 10, FontWeight = FontWeights.SemiBold,
            Foreground = new SolidColorBrush(Color.FromRgb(0x2B, 0x57, 0x9A)),
            Margin = new Thickness(16, 10, 16, 0)
        });
        _translationText = new TextBlock
        {
            FontSize = 12, TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(16, 4, 16, 10),
            Foreground = new SolidColorBrush(Color.FromRgb(0x33, 0x33, 0x33))
        };
        _translationBar.Children.Add(_translationText);
        _mainPanel.Children.Add(_translationBar);

        // Title area
        _titleBlock = new TextBlock
        {
            Text = text.Length > 80 ? text[..80] + "…" : text,
            FontWeight = FontWeights.SemiBold, FontSize = 14,
            Padding = new Thickness(16, 14, 16, 6),
            TextWrapping = TextWrapping.Wrap
        };
        _mainPanel.Children.Add(_titleBlock);

        // Status
        _status = new TextBlock
        {
            Text = "正在解释…", Foreground = new SolidColorBrush(Colors.Gray),
            FontSize = 12, Padding = new Thickness(16, 4, 16, 4)
        };
        _mainPanel.Children.Add(_status);

        // Content area
        _contentArea = new StackPanel { Margin = new Thickness(0) };
        _mainPanel.Children.Add(_contentArea);

        // Separator and footer
        _mainPanel.Children.Add(new Separator { Margin = new Thickness(16, 8, 16, 0), Background = new SolidColorBrush(Color.FromRgb(0xE8, 0xE8, 0xE8)) });

        var footer = new StackPanel { Margin = new Thickness(16, 8, 16, 14) };
        var btnRow = new StackPanel { Orientation = Orientation.Horizontal };
        var copyBtn = new Button { Content = "复制全文", Width = 80, Height = 28, FontSize = 12 };
        copyBtn.Click += (_, _) =>
        {
            var toCopy = _currentExplanation?.CopyableText ?? _status.Text;
            Clipboard.SetText(toCopy);
        };
        btnRow.Children.Add(copyBtn);

        _saveBtn = new Button
        {
            Content = "保存到 Obsidian", Width = 110, Height = 28, FontSize = 12,
            Margin = new Thickness(10, 0, 0, 0),
            Foreground = new SolidColorBrush(Color.FromRgb(0x2B, 0x57, 0x9A)),
            Visibility = Visibility.Collapsed
        };
        _saveBtn.Click += (_, _) =>
        {
            if (_currentExplanation != null) SaveRequested?.Invoke(_currentExplanation);
        };
        btnRow.Children.Add(_saveBtn);

        _saveStatus = new TextBlock { FontSize = 11, Margin = new Thickness(10, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center, Visibility = Visibility.Collapsed };
        btnRow.Children.Add(_saveStatus);

        footer.Children.Add(btnRow);
        _mainPanel.Children.Add(footer);
    }

    public void SetResult(Explanation explanation)
    {
        _currentExplanation = explanation;
        _status.Text = "";

        var mode = explanation.Mode;

        // Update title
        _titleBlock.Text = explanation.Title ?? _selectedText;

        // Translation bar
        if (!string.IsNullOrEmpty(explanation.Translation))
        {
            _translationText.Text = explanation.Translation;
            _translationBar.Visibility = Visibility.Visible;
        }

        // Clear previous content
        _contentArea.Children.Clear();

        if (mode == ExplanationMode.Passage)
        {
            // Passage summary
            if (!string.IsNullOrEmpty(explanation.PassageSummary))
                AddSection("整段分析", explanation.PassageSummary);

            // Term breakdown
            if (explanation.TermBreakdown?.Count > 0)
            {
                var termsHeader = new TextBlock
                {
                    Text = "术语拆解",
                    FontSize = 12, FontWeight = FontWeights.SemiBold,
                    Padding = new Thickness(16, 10, 16, 4),
                    Foreground = new SolidColorBrush(Color.FromRgb(0x33, 0x33, 0x33))
                };
                _contentArea.Children.Add(termsHeader);

                foreach (var term in explanation.TermBreakdown)
                {
                    var termPanel = new StackPanel { Margin = new Thickness(16, 2, 16, 2) };
                    var chip = new Button
                    {
                        Content = $"{(string.IsNullOrEmpty(term.Translated) || term.Translated == term.Term ? term.Term : $"{term.Term}（{term.Translated}）")}",
                        Background = new SolidColorBrush(Color.FromRgb(0xF0, 0xF0, 0xF0)),
                        BorderThickness = new Thickness(0), FontSize = 12, FontWeight = FontWeights.SemiBold,
                        Padding = new Thickness(10, 4, 10, 4),
                        Cursor = System.Windows.Input.Cursors.Hand,
                        HorizontalAlignment = HorizontalAlignment.Left
                    };
                    chip.Click += (_, _) =>
                    {
                        DeepExplainRequested?.Invoke(term.Term, explanation);
                    };
                    termPanel.Children.Add(chip);

                    if (!string.IsNullOrEmpty(term.Gloss))
                    {
                        var gloss = new TextBlock
                        {
                            Text = term.Gloss,
                            FontSize = 12, TextWrapping = TextWrapping.Wrap,
                            Margin = new Thickness(0, 2, 0, 0),
                            Foreground = new SolidColorBrush(Color.FromRgb(0x66, 0x66, 0x66))
                        };
                        termPanel.Children.Add(gloss);
                    }

                    if (!string.IsNullOrEmpty(term.Detail))
                    {
                        termPanel.Children.Add(new TextBlock
                        {
                            Text = term.Detail, FontSize = 11, TextWrapping = TextWrapping.Wrap,
                            Margin = new Thickness(0, 2, 0, 0),
                            Foreground = new SolidColorBrush(Color.FromRgb(0x55, 0x55, 0x55))
                        });
                    }

                    _contentArea.Children.Add(termPanel);
                }
            }
        }
        else
        {
            // Term mode fields
            if (!string.IsNullOrEmpty(explanation.OneLine))
                AddSection(null, explanation.OneLine, true);

            if (!string.IsNullOrEmpty(explanation.Definition))
                AddSection("它是什么", explanation.Definition);

            if (!string.IsNullOrEmpty(explanation.WhyItMatters))
                AddSection("为什么重要", explanation.WhyItMatters);

            if (!string.IsNullOrEmpty(explanation.InContext))
                AddSection("当前语境", explanation.InContext);

            if (!string.IsNullOrEmpty(explanation.Example))
                AddSection("例子", explanation.Example);
        }

        // Related concepts (clickable)
        if (explanation.RelatedConcepts?.Count > 0)
        {
            var relHeader = new TextBlock
            {
                Text = "相关概念",
                FontSize = 12, FontWeight = FontWeights.SemiBold,
                Padding = new Thickness(16, 10, 16, 4),
                Foreground = new SolidColorBrush(Color.FromRgb(0x33, 0x33, 0x33))
            };
            _contentArea.Children.Add(relHeader);

            var chips = new WrapPanel { Margin = new Thickness(16, 0, 16, 0) };
            foreach (var concept in explanation.RelatedConcepts)
            {
                var chip = new Button
                {
                    Content = concept,
                    Background = new SolidColorBrush(Color.FromRgb(0xE8, 0xF0, 0xFE)),
                    BorderThickness = new Thickness(0), FontSize = 11,
                    Padding = new Thickness(8, 3, 8, 3), Margin = new Thickness(0, 0, 6, 4),
                    Cursor = System.Windows.Input.Cursors.Hand,
                    Foreground = new SolidColorBrush(Color.FromRgb(0x2B, 0x57, 0x9A))
                };
                chip.Click += (_, _) => RelatedConceptClicked?.Invoke(concept);
                chips.Children.Add(chip);
            }
            _contentArea.Children.Add(chips);
        }

        // Text fallback
        if (!string.IsNullOrEmpty(explanation.TextFallback))
        {
            _contentArea.Children.Add(new TextBlock
            {
                Text = explanation.TextFallback,
                FontSize = 12, TextWrapping = TextWrapping.Wrap,
                Padding = new Thickness(16, 8, 16, 8)
            });
        }

        // Show save button
        _saveBtn.Visibility = Visibility.Visible;
    }

    public void SetError(string error)
    {
        _status.Text = "请求失败";
        _status.Foreground = new SolidColorBrush(Color.FromRgb(0xCC, 0x33, 0x33));
        _contentArea.Children.Clear();
        _contentArea.Children.Add(new TextBlock
        {
            Text = error, FontSize = 12, TextWrapping = TextWrapping.Wrap,
            Padding = new Thickness(16, 8, 16, 8),
            Foreground = new SolidColorBrush(Color.FromRgb(0xCC, 0x33, 0x33))
        });
    }

    public void UpdatePartial(Explanation partial)
    {
        _status.Text = "正在生成…";
        _status.Foreground = new SolidColorBrush(Colors.Gray);
        // Show first available info
        if (_currentExplanation == null) _currentExplanation = partial;
        if (!string.IsNullOrEmpty(partial.Translation))
        {
            _translationText.Text = partial.Translation;
            _translationBar.Visibility = Visibility.Visible;
        }
        _titleBlock.Text = partial.Title ?? _selectedText;
    }

    public void ShowSaveStatus(string message, bool success)
    {
        _saveStatus.Text = message;
        _saveStatus.Foreground = new SolidColorBrush(success
            ? Color.FromRgb(0x26, 0x75, 0x4A)
            : Color.FromRgb(0xCC, 0x33, 0x33));
        _saveStatus.Visibility = Visibility.Visible;
    }

    private void AddSection(string? label, string content, bool emphasis = false)
    {
        if (label != null)
        {
            _contentArea.Children.Add(new TextBlock
            {
                Text = label, FontSize = 12, FontWeight = FontWeights.SemiBold,
                Padding = new Thickness(16, 10, 16, 4),
                Foreground = new SolidColorBrush(Color.FromRgb(0x33, 0x33, 0x33))
            });
        }
        _contentArea.Children.Add(new TextBlock
        {
            Text = content, FontSize = emphasis ? 14 : 12,
            FontWeight = emphasis ? FontWeights.SemiBold : FontWeights.Normal,
            TextWrapping = TextWrapping.Wrap,
            Padding = new Thickness(16, emphasis ? 6 : 0, 16, 4),
            Foreground = new SolidColorBrush(emphasis ? Color.FromRgb(0x1A, 0x1A, 0x1A) : Color.FromRgb(0x55, 0x55, 0x55))
        });
    }
}
