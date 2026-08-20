@echo off
setlocal
cd /d "%~dp0"

echo ==========================================================
echo   Send the latest fixes to GitHub
echo ==========================================================
echo.

where git >nul 2>nul
if errorlevel 1 (
  echo   ERROR: git is not installed on this PC.
  pause
  exit /b 1
)

echo   Files that changed:
git status --short
echo.

git diff --quiet --exit-code
if errorlevel 1 goto docommit
git diff --cached --quiet --exit-code
if errorlevel 1 goto docommit
echo   No file changes found. Trying to push whatever is already committed...
goto dopush

:docommit
echo   Committing...
git add -A
if errorlevel 1 goto failed
git commit -m "update from Claude"
if errorlevel 1 goto commitfailed

:dopush
echo   Pushing...
git push
if errorlevel 1 goto failed

echo.
echo ==========================================================
echo   DONE. A new build has started.
echo.
echo   Watch it here:
echo   https://github.com/kanphong-hub/chrome-queue-monitor-mac/actions
echo.
echo   Refresh that page - a NEW run should appear at the top.
echo ==========================================================
echo.
pause
exit /b 0

:commitfailed
echo.
echo   ***  THE COMMIT FAILED  ***
echo   Nothing was sent to GitHub. Copy the message above and send it to Claude.
echo.
pause
exit /b 1

:failed
echo.
echo   ***  SOMETHING WENT WRONG  ***
echo   Copy everything above and send it to Claude.
echo.
pause
exit /b 1
