@echo off
setlocal
pushd "%~dp0" || exit /b 1
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "couchpad-daemon.exe" goto failed
"%CSC%" /nologo /target:winexe /optimize+ /codepage:65001 /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /out:CouchPad.exe Tray.cs
if errorlevel 1 goto failed
echo Built CouchPad.exe
popd
exit /b 0
:failed
echo Build failed. Check .NET Framework 4.x, Tray.cs and couchpad-daemon.exe.
popd
pause
exit /b 1
