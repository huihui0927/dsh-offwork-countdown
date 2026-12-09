@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo 启动下班小女仆（exe 版）...
start "" "%~dp0OffWorkPet.exe"
timeout /t 2 >nul
echo.
echo 状态（desktop\status.json）：
if exist status.json type status.json
echo.
if exist run.log (
  echo 运行日志（末尾 20 行）：
  powershell -NoProfile -Command "Get-Content '%~dp0run.log' -Tail 20"
)
if exist crash.log (
  echo.
  echo [错误日志]
  type crash.log
)
echo.
pause
