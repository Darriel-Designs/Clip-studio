@echo off
rem TEST ONLY: the browser that draws a cover or opens a window (CLIP_BROWSER_EXE). It records its arguments and shows nothing. ASCII only.
echo browser %* >> "%CLIPWALK_LOG%"
exit /b 1