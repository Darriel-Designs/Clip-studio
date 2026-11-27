# Windows of other programs, for the Resolve tab: find one, read where it is, put it somewhere, bring it to the front.
# Pure helpers. Nothing in this file starts, closes or sends keys to any program, and nothing reads or changes what is
# inside a window: only where the window is and whether it is in front. ASCII-only source.
#
# Find-ResolveWindow looks for the main window of a program called Resolve. For the checks only, the setting
# CLIPSTUDIO_RESOLVE_MATCH names a window TITLE instead: that window is found (and no program called Resolve is looked at).
# Positions are in screen pixels, as GetWindowRect gives them (the invisible frame Windows 10 and 11 keep round a window included).

if (-not ('ClipStudio.WinApi' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace ClipStudio {
    [StructLayout(LayoutKind.Sequential)] public struct WinRect { public int Left; public int Top; public int Right; public int Bottom; }
    public static class WinApi {
        public delegate bool EnumProc(IntPtr h, IntPtr l);
        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder sb, int max);
        [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out WinRect r);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
        [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
        public static IntPtr[] ByTitle(string title) {
            List<IntPtr> found = new List<IntPtr>();
            EnumWindows(delegate (IntPtr h, IntPtr l) {
                if (!IsWindowVisible(h)) return true;
                int n = GetWindowTextLength(h); if (n <= 0) return true;
                StringBuilder sb = new StringBuilder(n + 1); GetWindowText(h, sb, sb.Capacity);
                if (string.Equals(sb.ToString(), title, StringComparison.OrdinalIgnoreCase)) found.Add(h);
                return true;
            }, IntPtr.Zero);
            return found.ToArray();
        }
        public static string TitleOf(IntPtr h) { int n = GetWindowTextLength(h); StringBuilder sb = new StringBuilder(n + 1); GetWindowText(h, sb, sb.Capacity); return sb.ToString(); }
    }
}
'@
}

# The window of DaVinci Resolve, or $null when it is not open: @{ Handle; Title; ProcessId }.
function Find-ResolveWindow {
    $h = [IntPtr]::Zero
    if ($env:CLIPSTUDIO_RESOLVE_MATCH) {
        $hits = [ClipStudio.WinApi]::ByTitle([string]$env:CLIPSTUDIO_RESOLVE_MATCH)
        if ($hits.Count) { $h = $hits[0] }
    } else {
        foreach ($p in @(Get-Process -Name 'Resolve' -ErrorAction SilentlyContinue)) {
            if ($p.MainWindowHandle -ne [IntPtr]::Zero -and [ClipStudio.WinApi]::IsWindowVisible($p.MainWindowHandle)) { $h = $p.MainWindowHandle; break }
        }
    }
    if ($h -eq [IntPtr]::Zero -or -not [ClipStudio.WinApi]::IsWindow($h)) { return $null }
    $procId = [uint32]0; [void][ClipStudio.WinApi]::GetWindowThreadProcessId($h, [ref]$procId)
    return [pscustomobject]@{ Handle = $h; Title = [ClipStudio.WinApi]::TitleOf($h); ProcessId = [int]$procId }
}

# Where a window is, in screen pixels: Left, Top, Right, Bottom, Width, Height. $null when the window is gone.
function Get-WindowRectPx([IntPtr]$Handle) {
    $r = New-Object ClipStudio.WinRect
    if (-not [ClipStudio.WinApi]::GetWindowRect($Handle, [ref]$r)) { return $null }
    return [pscustomobject]@{ Left = $r.Left; Top = $r.Top; Right = $r.Right; Bottom = $r.Bottom; Width = ($r.Right - $r.Left); Height = ($r.Bottom - $r.Top) }
}

# Puts a window at x, y with width w and height h (screen pixels). A minimised or maximised window is first brought back to its
# normal size, because a window in either state ignores a new place. Not made the active window, its order is not changed.
function Move-WindowTo([IntPtr]$Handle, [int]$X, [int]$Y, [int]$W, [int]$H) {
    if ([ClipStudio.WinApi]::IsIconic($Handle) -or [ClipStudio.WinApi]::IsZoomed($Handle)) { [void][ClipStudio.WinApi]::ShowWindow($Handle, 9) }      # SW_RESTORE
    # SWP_NOZORDER 0x0004, SWP_NOACTIVATE 0x0010
    return [ClipStudio.WinApi]::SetWindowPos($Handle, [IntPtr]::Zero, $X, $Y, $W, $H, 0x0014)
}

# Brings a window to the front and makes it the one in use. Windows lets only the program in use hand that on, so this joins
# the input of the window that has it for the moment of the call (no key is sent). Returns $true when the window is in front.
function Show-WindowFront([IntPtr]$Handle) {
    if (-not [ClipStudio.WinApi]::IsWindow($Handle)) { return $false }
    if ([ClipStudio.WinApi]::IsIconic($Handle)) { [void][ClipStudio.WinApi]::ShowWindow($Handle, 9) }
    $me = [ClipStudio.WinApi]::GetCurrentThreadId(); $fg = [ClipStudio.WinApi]::GetForegroundWindow(); $pid2 = [uint32]0
    $fgThread = if ($fg -ne [IntPtr]::Zero) { [ClipStudio.WinApi]::GetWindowThreadProcessId($fg, [ref]$pid2) } else { [uint32]0 }
    $joined = $false
    if ($fgThread -ne 0 -and $fgThread -ne $me) { $joined = [ClipStudio.WinApi]::AttachThreadInput($me, $fgThread, $true) }
    try {
        # up in the order of windows without taking the focus (HWND_TOPMOST -1 then HWND_NOTOPMOST -2; NOSIZE 1, NOMOVE 2, NOACTIVATE 0x10)
        [void][ClipStudio.WinApi]::SetWindowPos($Handle, [IntPtr](-1), 0, 0, 0, 0, 0x0013)
        [void][ClipStudio.WinApi]::SetWindowPos($Handle, [IntPtr](-2), 0, 0, 0, 0, 0x0013)
        [void][ClipStudio.WinApi]::BringWindowToTop($Handle)
        [void][ClipStudio.WinApi]::SetForegroundWindow($Handle)
    } finally { if ($joined) { [void][ClipStudio.WinApi]::AttachThreadInput($me, $fgThread, $false) } }
    return ([ClipStudio.WinApi]::GetForegroundWindow() -eq $Handle)
}
