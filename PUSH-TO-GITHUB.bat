@echo off
setlocal
cd /d "%~dp0"

echo ==========================================================
echo   Queue Monitor for Mac  -  first push to GitHub
echo ==========================================================
echo.
echo   BEFORE running this, create the EMPTY repository:
echo     1. Open  https://github.com/new
echo     2. Owner:       kanphong-hub
echo     3. Repository:  chrome-queue-monitor-mac
echo     4. Visibility:  Public   (public = free unlimited Mac build minutes)
echo     5. Tick NOTHING else (no README, no .gitignore, no license)
echo     6. Click "Create repository"
echo.
pause

where git >nul 2>nul
if errorlevel 1 (
  echo.
  echo   ERROR: git is not installed on this PC.
  echo   Install it from https://git-scm.com/download/win  then run this again.
  echo.
  pause
  exit /b 1
)

if not exist ".git" (
  echo   Creating the repository...
  git init
  if errorlevel 1 goto failed
)

echo   Setting this repository's identity...
git config user.name "kanphong-hub"
if errorlevel 1 goto failed
git config user.email "kanphong2540@gmail.com"
if errorlevel 1 goto failed
REM Windows marks every file executable; without this git reports all files
REM as modified forever.
git config core.fileMode false
if errorlevel 1 goto failed

echo   Staging every file...
git add -A
if errorlevel 1 goto failed

git diff --cached --quiet --exit-code
if errorlevel 1 goto docommit
echo   Nothing new to commit - using what is already committed.
goto setremote

:docommit
echo   Committing...
git commit -m "Queue Monitor for Mac - Delivery 1: scaffold, permissions, window list"
if errorlevel 1 goto commitfailed

:setremote
echo   Setting the remote...
git remote remove origin >nul 2>nul
git remote add origin https://github.com/kanphong-hub/chrome-queue-monitor-mac.git
if errorlevel 1 goto failed

echo   Making sure the branch is called main...
git branch -M main
if errorlevel 1 goto failed

echo   Pushing...
echo   (If a login window appears, sign in to GitHub as kanphong-hub.)
echo.
git push -u origin main
if errorlevel 1 goto failed

echo.
echo ==========================================================
echo   DONE. The Mac build starts automatically.
echo.
echo   Watch it here:
echo   https://github.com/kanphong-hub/chrome-queue-monitor-mac/actions
echo.
echo   GREEN - open the run, scroll to Artifacts, download
echo           QueueMonitor-dmg
echo   RED   - open the run, scroll to Artifacts, download
echo           build-log and send the FIRST error to Claude.
echo           A red first build is normal and costs you nothing.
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
