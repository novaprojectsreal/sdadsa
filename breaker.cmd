@echo off
setlocal
chcp 65001 >nul
title BREAKER
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0breaker.ps1" %*
set "CODE=%ERRORLEVEL%"
if not "%CODE%"=="0" (
  echo.
  echo   BREAKER hata kodu: %CODE%
  pause
)
endlocal & exit /b %CODE%
