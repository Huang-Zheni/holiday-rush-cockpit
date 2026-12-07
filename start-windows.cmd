@echo off
rem Holiday Rush Cockpit: double-click to build, start and open the cockpit (Windows, Docker Desktop).
setlocal
cd /d "%~dp0"
title Holiday Rush Cockpit
echo.
echo  Holiday Rush Cockpit
echo  --------------------
docker info >nul 2>&1
if errorlevel 1 (
  echo  Docker Desktop is not running. Start it, wait until it says "Engine running", then double-click this file again.
  echo.
  pause
  exit /b 1
)
echo  Building and starting. The first build takes a few minutes: it loads the CrunchCo data,
echo  builds the cubes and creates the KPIs inside the image.
echo.
docker compose up -d --build
if errorlevel 1 (
  echo.
  echo  The build or start failed; the messages above say why. If port 52773 or 1972 is in use,
  echo  stop the other container first, then double-click this file again.
  echo.
  pause
  exit /b 1
)
echo.
echo  Waiting for the cockpit to answer
set /a tries=0
:wait
set /a tries+=1
curl.exe -s -o nul -w "%%{http_code}" http://localhost:52773/api/holidayrush/v1/ > "%TEMP%\hrc-code.txt" 2>nul
set /p code=<"%TEMP%\hrc-code.txt"
if "%code%"=="200" goto ready
if %tries% geq 60 goto slow
timeout /t 5 /nobreak >nul
goto wait
:slow
echo  The cockpit did not answer within five minutes. Check "docker compose logs sco", then open
echo  http://localhost:52773/holidayrush/index.html yourself.
pause
exit /b 1
:ready
echo  Ready. Opening http://localhost:52773/holidayrush/index.html
start "" http://localhost:52773/holidayrush/index.html
echo.
echo  To stop it later: docker compose down (in this folder).
echo.
pause
