@echo off
rem TEST ONLY: a stand-in for ffmpeg under its Mac name. It records its arguments (CLIPWALK_LOG) and, when the last argument is a .png or .jpg name, writes a tiny
rem picture there (CLIPWALK_PNG, a real picture the test made), so a still really comes back through it. ASCII only.
echo ffmpeg %* >> "%CLIPWALK_LOG%"
set "LAST="
for %%a in (%*) do set "LAST=%%~a"
if not defined LAST exit /b 0
if not defined CLIPWALK_PNG exit /b 0
if /i "%LAST:~-4%"==".png" copy /y "%CLIPWALK_PNG%" "%LAST%" >nul
if /i "%LAST:~-4%"==".jpg" copy /y "%CLIPWALK_PNG%" "%LAST%" >nul
exit /b 0