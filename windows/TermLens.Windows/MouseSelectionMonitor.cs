using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows;
using Forms = System.Windows.Forms;

namespace TermLens.Windows;
public sealed class MouseSelectionMonitor : IDisposable
{
    private const int WhMouseLl = 14, WmLButtonDown = 0x0201, WmLButtonUp = 0x0202;
    private readonly Func<string, Point, Task> selected;
    private IntPtr hook = IntPtr.Zero; private LowLevelMouseProc? proc; private Point down;
    public MouseSelectionMonitor(Func<string, Point, Task> selected) => this.selected = selected;
    public void Start() { proc = HookCallback; hook = SetWindowsHookEx(WhMouseLl, proc, GetModuleHandle(Process.GetCurrentProcess().MainModule!.ModuleName), 0); }
    private IntPtr HookCallback(int code, IntPtr wParam, IntPtr lParam)
    {
        if (code >= 0) {
            var point = Marshal.PtrToStructure<MsLlHookStruct>(lParam).pt;
            if ((int)wParam == WmLButtonDown) down = point;
            if ((int)wParam == WmLButtonUp && Math.Abs(point.X - down.X) + Math.Abs(point.Y - down.Y) >= 4) _ = CaptureAsync(point);
        }
        return CallNextHookEx(hook, code, wParam, lParam);
    }
    private async Task CaptureAsync(Point point)
    {
        await Task.Delay(120);
        string? before = null, text = null;
        await Application.Current.Dispatcher.InvokeAsync(() => {
            try { before = Clipboard.ContainsText() ? Clipboard.GetText() : null; SendKeys.SendWait("^c"); Thread.Sleep(100); text = Clipboard.ContainsText() ? Clipboard.GetText() : null; if (before is not null) Clipboard.SetText(before); }
            catch { }
        });
        text = text?.Trim();
        if (!string.IsNullOrEmpty(text) && text.Length <= 8000) await selected(text, point);
    }
    public void Dispose() { if (hook != IntPtr.Zero) UnhookWindowsHookEx(hook); hook = IntPtr.Zero; }
    private delegate IntPtr LowLevelMouseProc(int nCode, IntPtr wParam, IntPtr lParam);
    [StructLayout(LayoutKind.Sequential)] private struct MsLlHookStruct { public Point pt; public uint mouseData, flags, time; public IntPtr dwExtraInfo; }
    [DllImport("user32.dll")] private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelMouseProc callback, IntPtr module, uint threadId);
    [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Auto)] private static extern IntPtr GetModuleHandle(string moduleName);
}
