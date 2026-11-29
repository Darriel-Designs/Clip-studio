@echo off
rem TEST ONLY: a stand-in for ffprobe under its Mac name. It records its arguments and answers a 5 second length (and one audio stream). ASCII only.
echo ffprobe %* >> "%CLIPWALK_LOG%"
echo 5.000000
exit /b 0