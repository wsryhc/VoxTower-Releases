@echo off
setlocal
cd /d "%~dp0"
if not exist "client\voxtower.exe" goto missing
if not exist "web\index.html" goto missing
if not exist "client\voxtower-core.exe" goto missing
if not exist "web\voxtower.js" goto missing
echo VoxTower V36 - Temporary rooms and permanent servers [Web V36]
echo Android: join via LAN or HTTPS invitation. Public hosting uses a private coordinator key or an official community pass.
echo Web client: http://127.0.0.1:8787/
echo Listen on this PC: http://127.0.0.1:8787/?listen=1
echo Web directory: "%~dp0web"
echo Create a room in Windows, then paste its link in a browser on THIS computer.
echo Keep this window open. Press Ctrl+C here to stop the local server.
powershell.exe -NoProfile -Command "$c=New-Object System.Net.Sockets.TcpClient; try {$c.Connect('127.0.0.1',8787); exit 1} catch {exit 0} finally {$c.Dispose()}"
if errorlevel 1 (
  echo Port 8787 is in use. Starting the app only. LAN rooms use port 8788.
  echo If the browser still shows an older version, close the old local core and restart this launcher.
  start "VoxTower" /D "%~dp0client" "%~dp0client\voxtower.exe"
  exit /b 0
)
start "VoxTower" /D "%~dp0client" "%~dp0client\voxtower.exe"
"%~dp0client\voxtower-core.exe" -web "%~dp0web"
if errorlevel 1 pause
exit /b
:missing
echo Run scripts\Build-Local.ps1 first, then open dist\VoxTower-local\Start-Local.cmd.
pause
exit /b 1
