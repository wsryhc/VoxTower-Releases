@echo off
setlocal
if not exist "%~dp0client\voxtower.exe" exit /b 1
echo Register .voxpack files for VoxTower in your current Windows account?
choice /C YN /N /M "Y = register, N = cancel "
if errorlevel 2 exit /b 0
set "VOX_EXE=%~dp0client\voxtower.exe"
powershell.exe -NoProfile -Command "$ErrorActionPreference='Stop';$base='HKCU:\Software\Classes';$prog='VoxTower.Pack';$action=$base+'\'+$prog+'\shell\open\command';$ext=$base+'\.voxpack'; New-Item -Path $action -Force | Out-Null; $q=[char]34; Set-Item -LiteralPath $action -Value ($q+$env:VOX_EXE+$q+' '+$q+'%%1'+$q);if(!(Test-Path $ext)){New-Item -Path $ext | Out-Null};Set-Item -LiteralPath $ext -Value $prog;Write-Host 'Registered. Open a .voxpack to preview it.'"
if errorlevel 1 pause
endlocal
