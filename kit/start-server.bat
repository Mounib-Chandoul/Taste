@echo off
setlocal
cd /d "%~dp0"

where py >nul 2>nul
if %errorlevel%==0 (
  set "PY=py -3"
) else (
  set "PY=python"
)

if not exist ".venv" (
  echo [1/3] Creating a private Python environment...
  %PY% -m venv .venv
  if errorlevel 1 goto fail
)

if exist ".env" goto ready
echo [2/3] First run: creating .env from the example...
copy /Y ".env.example" ".env" >nul
echo.
echo EDIT .env NOW:
echo   MUSIC_DIR      = folder that contains your songs
echo   ADMIN_PASSWORD = your own password ^(8+ characters^)
echo Save it, then run this file again to start the server.
notepad .env
exit /b 0

:ready
echo [2/3] Installing/updating packages...
".venv\Scripts\python.exe" -m pip install -q -r requirements.txt
if errorlevel 1 goto fail
echo [3/3] Starting Music Lab on http://localhost:4533
echo In the app, use  http://^<this-pc-ip^>:4533  as the Server.
echo Press Ctrl+C here to stop the server.
".venv\Scripts\python.exe" -m uvicorn app.main:app --host 0.0.0.0 --port 4533
pause
exit /b 0

:fail
echo.
echo Setup failed. Make sure Python 3.10+ is installed and try again.
pause
exit /b 1
