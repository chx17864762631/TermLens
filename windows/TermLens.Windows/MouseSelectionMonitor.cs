using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation;
using Forms = System.Windows.Forms;

namespace TermLens.Windows;

public sealed class MouseSelectionMonitor : IDisposable
{
    private const int WhMouseLl = 14, WmLButtonDown = 0x0201, WmLButtonUp = 0x0202;
    private readonly Func<SelectionCapture, Task> _selected;
    private IntPtr _hook = IntPtr.Zero;
    private LowLevelMouseProc? _proc;
    private Point _down;

    public MouseSelectionMonitor(Func<SelectionCapture, Task> selected) => _selected = selected;

    public void Start()
    {
        _proc = HookCallback;
        _hook = SetWindowsHookEx(WhMouseLl, _proc, GetModuleHandle(Process.GetCurrentProcess().MainModule!.ModuleName), 0);
    }

    private IntPtr HookCallback(int code, IntPtr wParam, IntPtr lParam)
    {
        if (code >= 0)
        {
            var point = Marshal.PtrToStructure<MsLlHookStruct>(lParam).pt;
            if ((int)wParam == WmLButtonDown) _down = point;
            if ((int)wParam == WmLButtonUp && Math.Abs(point.X - _down.X) + Math.Abs(point.Y - _down.Y) >= 4)
                _ = CaptureAsync(point);
        }
        return CallNextHookEx(_hook, code, wParam, lParam);
    }

    private async Task CaptureAsync(Point point)
    {
        await Task.Delay(120);
        string? before = null, text = null;
        string surrounding = "";
        var debugSteps = new List<string>();

        try
        {
            // Try UI Automation first (like macOS Accessibility API)
            var focused = AutomationElement.FocusedElement;
            if (focused != null)
            {
                debugSteps.Add("UIA:Focused");
                // Try to get selected text via UIA TextPattern
                TextPattern? textPattern = null;
                try { textPattern = focused.GetCurrentPattern(TextPattern.Pattern) as TextPattern; } catch { }

                if (textPattern != null)
                {
                    debugSteps.Add("UIA:TextPattern");
                    var selection = textPattern.GetSelection();
                    if (selection != null && selection.Length > 0)
                    {
                        debugSteps.Add($"UIA:Sel={selection.Length}");
                        text = string.Join(" ", selection.Select(r => r.GetText(-1))).Trim();
                        if (!string.IsNullOrEmpty(text) && text.Length <= 4000)
                        {
                            // Get surrounding context from the document range
                            try
                            {
                                var docRange = textPattern.DocumentRange;
                                var fullText = docRange.GetText(-1);
                                if (!string.IsNullOrEmpty(fullText))
                                {
                                    var idx = fullText.IndexOf(text, StringComparison.Ordinal);
                                    if (idx >= 0)
                                    {
                                        var start = Math.Max(0, idx - 220);
                                        var end = Math.Min(fullText.Length, idx + text.Length + 220);
                                        surrounding = fullText[start..end];
                                    }
                                }
                            }
                            catch { }
                        }
                    }
                }

                // Fallback: try ValuePattern (but skip if value is just a URL)
                if (string.IsNullOrEmpty(text))
                {
                    try
                    {
                        if (focused.TryGetCurrentPattern(ValuePattern.Pattern, out var vp) && vp is ValuePattern valuePat)
                        {
                            var val = valuePat.Current.Value?.Trim();
                            if (!string.IsNullOrEmpty(val) && !IsJustUrl(val))
                            {
                                text = val;
                                debugSteps.Add("UIA:ValuePattern");
                            }
                            else if (!string.IsNullOrEmpty(val))
                            {
                                debugSteps.Add($"UIA:ValuePattern:URL({val.Length})");
                            }
                        }
                    }
                    catch { }
                }

                // Get surrounding text from parent/ancestor elements
                if (!string.IsNullOrEmpty(text) && string.IsNullOrEmpty(surrounding))
                {
                    try { surrounding = CollectSurroundingText(focused, text); } catch { }
                }
            }
            else
            {
                debugSteps.Add("UIA:NoFocus");
            }
        }
        catch (Exception ex) { debugSteps.Add($"UIA:Err={ex.Message}"); }

        // Clipboard fallback (like macOS PasteboardSnapshot)
        if (string.IsNullOrEmpty(text))
        {
            debugSteps.Add("CLIP:Try");
            await Application.Current.Dispatcher.InvokeAsync(() =>
            {
                try
                {
                    before = Forms.Clipboard.ContainsText() ? Forms.Clipboard.GetText() : null;
                    Forms.SendKeys.SendWait("^c");
                    System.Threading.Thread.Sleep(150);
                    text = Forms.Clipboard.ContainsText() ? Forms.Clipboard.GetText() : null;
                    if (before != null) Forms.Clipboard.SetText(before); // Restore original clipboard
                    debugSteps.Add(text != null ? $"CLIP:OK len={text.Length}" : "CLIP:Null");
                }
                catch (Exception ex) { debugSteps.Add($"CLIP:Err={ex.Message}"); }
            });
        }

        text = text?.Trim();
        if (!string.IsNullOrEmpty(text))
        {
            var beforeClean = text.Length;
            text = CleanCapturedText(text);
            debugSteps.Add($"Clean:{beforeClean}->{(text?.Length ?? 0)}");
        }
        else
        {
            debugSteps.Add("Text:Empty");
        }

        // Reject text that is primarily a URL or URL fragments
        var isUrlOnly = false;
        if (!string.IsNullOrEmpty(text) && IsJustUrl(text))
        {
            debugSteps.Add($"Text:IsJustUrl({text.Length})");
            isUrlOnly = true;
            text = text.Length > 200 ? text[..200] : text; // truncate for display
        }

        if (!string.IsNullOrEmpty(text) && text.Length <= 8000)
        {
            await _selected(new SelectionCapture
            {
                Text = text,
                SurroundingText = surrounding,
                MouseLocation = point,
                IsUrlOnly = isUrlOnly
            });
        }
        else if (!string.IsNullOrEmpty(text))
        {
            debugSteps.Add($"Text:TooLong={text.Length}");
        }

        // Write debug log for diagnosis
        try
        {
            var logPath = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "termlens_capture.log");
            System.IO.File.AppendAllText(logPath,
                $"{DateTime.Now:HH:mm:ss.fff} | {string.Join(" → ", debugSteps)}\n");
        }
        catch { }
    }

    /// <summary>
    /// Climb the UIA tree like macOS climbs AX tree, collecting text from ancestor elements.
    /// </summary>
    private static string CollectSurroundingText(AutomationElement element, string selected)
    {
        var pieces = new List<string>();
        var current = element;
        for (int level = 0; level < 7 && current != null; level++)
        {
            pieces.Add(ElementText(current));
            try { current = TreeWalker.ControlViewWalker.GetParent(current); } catch { break; }
        }

        var joined = string.Join(" ", pieces.Where(p => p.Length > 0));
        if (string.IsNullOrEmpty(joined)) return "";

        // Find context window around the selected text
        var idx = joined.IndexOf(selected, StringComparison.OrdinalIgnoreCase);
        if (idx >= 0)
        {
            var start = Math.Max(0, idx - 520);
            var end = Math.Min(joined.Length, idx + selected.Length + 520);
            return joined[start..end];
        }
        return joined.Length > 1200 ? joined[..1200] : joined;
    }

    private static string ElementText(AutomationElement el)
    {
        try
        {
            var name = el.Current.Name ?? "";
            var value = "";
            try { if (el.TryGetCurrentPattern(ValuePattern.Pattern, out var vp) && vp is ValuePattern v) value = v.Current.Value ?? ""; } catch { }
            var help = el.Current.HelpText ?? "";
            return string.Join(" ", new[] { name, value, help }.Where(s => s.Length > 0)).Trim();
        }
        catch { return ""; }
    }

    /// <summary>
    /// Returns true if the text is primarily a URL or URL parameter string,
    /// not actual content worth sending to the AI.
    /// </summary>
    private static bool IsJustUrl(string text)
    {
        if (string.IsNullOrWhiteSpace(text)) return true;
        var trimmed = text.Trim();
        // Starts with http/https
        if (trimmed.StartsWith("http://") || trimmed.StartsWith("https://")) return true;
        // WeChat article URL fragments: ?__biz=...&mid=... etc
        if (trimmed.StartsWith("?") && trimmed.Contains("__biz=")) return true;
        // Pure URL-parameter-looking text (mostly &, =, % encoded chars, long with no CJK)
        if (trimmed.Length > 100)
        {
            var cjkCount = trimmed.Count(c => c >= 0x4E00 && c <= 0x9FFF);
            var alphaCount = trimmed.Count(char.IsLetter);
            if (cjkCount == 0 && alphaCount < 20 && (trimmed.Contains("__biz=") || trimmed.Contains("mp.weixin.qq.com")))
                return true;
        }
        return false;
    }

    /// <summary>
    /// Strip URLs and common Chinese content-platform attribution from captured text.
    /// WeChat/JianShu/Zhihu/etc append article links to clipboard on copy.
    /// </summary>
    private static string CleanCapturedText(string text)
    {
        try
        {
            var cleaned = text;
            // Remove bare URLs (http/https) — these are common in WeChat copy
            cleaned = Regex.Replace(cleaned, @"https?://[^\s]+", "");
            // Remove markdown links: [text](url) — keep the display text
            cleaned = Regex.Replace(cleaned, @"\[([^\]]*)\]\(https?://[^\)]+\)", "$1");
            // Remove WeChat article URL fragments without scheme
            cleaned = Regex.Replace(cleaned, @"\bmp\.weixin\.qq\.com\S*", "");
            // Remove common trailing attribution patterns (WeChat/JianShu/Zhihu etc)
            cleaned = Regex.Replace(cleaned, @"\n[-—–]+\s*\S*(?:公众号|微信|阅读原文|来源|作者|链接|via|from).*$", "");
            cleaned = Regex.Replace(cleaned, @"\n{3,}", "\n\n");
            cleaned = cleaned.Trim();
            // If cleaning removed everything useful, return empty (not original URL)
            if (string.IsNullOrEmpty(cleaned)) return "";
            return cleaned;
        }
        catch { return text; }
    }

    public void Dispose()
    {
        if (_hook != IntPtr.Zero) UnhookWindowsHookEx(_hook);
        _hook = IntPtr.Zero;
    }

    private delegate IntPtr LowLevelMouseProc(int nCode, IntPtr wParam, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)]
    private struct MsLlHookStruct { public Point pt; public uint mouseData, flags, time; public IntPtr dwExtraInfo; }

    [DllImport("user32.dll")] private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelMouseProc callback, IntPtr module, uint threadId);
    [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Auto)] private static extern IntPtr GetModuleHandle(string moduleName);
}
