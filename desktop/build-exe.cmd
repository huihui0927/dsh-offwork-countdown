@echo off
rem 编译桌面小女仆（.NET Framework 4.8 + WPF + WinForms，无需安装任何 SDK）
setlocal
set SRC=%~dp0src\OffWorkPet.cs
set OUT=%~dp0..\OffWorkPet.exe
set CSC=C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe
set NET=C:\Windows\Microsoft.NET\Framework64\v4.0.30319

"%CSC%" /nologo /target:winexe /platform:anycpu /optimize+ /langversion:6 ^
  /out:"%OUT%" ^
  /reference:%NET%\WPF\PresentationFramework.dll ^
  /reference:%NET%\WPF\PresentationCore.dll ^
  /reference:%NET%\WPF\WindowsBase.dll ^
  /reference:%NET%\System.Xaml.dll ^
  /reference:%NET%\System.dll ^
  /reference:%NET%\System.Core.dll ^
  /reference:%NET%\System.Drawing.dll ^
  /reference:%NET%\System.Windows.Forms.dll ^
  /reference:%NET%\System.Web.Extensions.dll ^
  "%SRC%"

if errorlevel 1 (
  echo BUILD FAILED
  exit /b 1
)
echo BUILD OK
dir /b "%OUT%"
