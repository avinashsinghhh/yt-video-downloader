@echo off
title YouTube Ultra Downloader Launcher
cls
echo =======================================================
echo    🚀 Launching YouTube Ultra Downloader...
echo =======================================================
echo.
echo Starting local web server backend on http://localhost:5000 ...
echo.

powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \""%~dp0server.ps1\""' -WindowStyle Normal"

timeout /t 2 >nul
start http://localhost:5000

echo.
echo ✅ Application launched! Check your browser window.
echo.
pause
