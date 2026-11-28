' Double-click to open Clip Studio's web screens in a window of their own (Windows). Runs Start-ClipStudioWeb.ps1 with no console window (window style 0).
' UNTESTED LIVE (11-28). Installs nothing. ASCII-only source.
Set sh = CreateObject("WScript.Shell")
here = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & here & "\Start-ClipStudioWeb.ps1""", 0, False
