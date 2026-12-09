@echo off
chcp 65001 >nul
setlocal
set "HERE=%~dp0"
set "LINK=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\下班小女仆.lnk"
set "TARGET=%HERE%启动小女仆.vbs"
if not exist "%TARGET%" set "TARGET=%HERE%start.vbs"
if not exist "%TARGET%" (
  echo [ERROR] 找不到启动脚本，请把本文件放在小女仆文件夹里运行。
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut('%LINK%'); $s.TargetPath='%TARGET%'; $s.WorkingDirectory='%HERE%'; $s.Description='下班倒计时小女仆'; $s.Save()"
if exist "%LINK%" (
  echo [OK] 已添加开机自启：%LINK%
  echo      想取消就删掉那个快捷方式。
) else (
  echo [ERROR] 创建快捷方式失败。
)
echo.
pause
