@echo off
setlocal
pushd "%~dp0" || exit /b 1
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "lazydeck-daemon.exe" goto failed
set "ICON_ARG="
if exist "..\..\assets\icon\lazydeck.ico" set "ICON_ARG=/win32icon:..\..\assets\icon\lazydeck.ico"
if exist "lazydeck.ico" set "ICON_ARG=/win32icon:lazydeck.ico"
"%CSC%" /nologo /target:winexe /optimize+ /codepage:65001 /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.Web.Extensions.dll %ICON_ARG% /out:LazyDeck.exe Tray.cs ControlCenter.cs
if errorlevel 1 goto failed
echo Built LazyDeck.exe
popd
exit /b 0
:failed
echo Build failed. Check .NET Framework 4.x, Tray.cs and lazydeck-daemon.exe.
popd
pause
exit /b 1
