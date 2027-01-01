[CmdletBinding()]
param([switch]$Preview, [switch]$SkipBuild)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outputDir = Join-Path $root 'dist'
if ($Preview) { $outputDir = Join-Path $outputDir 'V39-test' }
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$binary = "$outputDir\voxtower-core-linux-amd64"
if (-not $SkipBuild) {
    & "$PSScriptRoot\Build-Web.ps1"
    $go = Join-Path $root '.tools\go\bin\go.exe'
    if (!(Test-Path -LiteralPath $go)) { $go = 'go' }
    $prev = $env:GOOS,$env:GOARCH,$env:CGO_ENABLED
    Push-Location "$root\server\core"
    try {
        & $go test -buildvcs=false ./...
        if ($LASTEXITCODE) { throw 'Go tests failed' }
        $env:GOOS='windows'
        $env:GOARCH='amd64'
        $env:CGO_ENABLED='0'
        & $go build -trimpath -ldflags '-s -w' -buildvcs=false -o "$outputDir\voxtower-core.exe" .
        if ($LASTEXITCODE) { throw 'Windows server build failed' }
        $env:GOOS='linux'
        $env:GOARCH='amd64'
        $env:CGO_ENABLED='0'
        & $go build -buildvcs=false -trimpath -ldflags '-s -w' -o $binary .
        if ($LASTEXITCODE) { throw 'Linux build failed' }
    } finally {
        $env:GOOS,$env:GOARCH,$env:CGO_ENABLED = $prev
        Pop-Location
    }
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zipPath = "$outputDir\VoxTower-Baota-linux-amd64.zip"
$assets = [ordered]@{
    'LICENSE' = "$root\LICENSE"
    'voxtower-core' = $binary
    'web/index.html' = "$root\apps\client\build\site\index.html"
    'web/voxtower.js' = "$root\apps\client\build\site\voxtower.js"
}
$assets['README.md']="$root\deploy\SELF-HOSTING.md"
foreach ($name in 'install.sh','update.sh','backup.sh','security.sh','voxtower.service','voxtower-temporary.service','nginx.conf') {
    $assets[$name] = "$root\deploy\baota\$name"
}
function Write-VoxTowerServerZip($assets, $zipPath) {
$stream = [IO.File]::Create("$zipPath.tmp")
try {
    $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($name in $assets.Keys) {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $assets[$name], $name) | Out-Null
        }
    } finally { $zip.Dispose() }
} finally { $stream.Dispose() }
Move-Item -LiteralPath "$zipPath.tmp" -Destination $zipPath -Force
Write-Output "Server bundle: $zipPath"
}
Write-VoxTowerServerZip $assets $zipPath
$win = [ordered]@{
    'voxtower-core.exe'="$outputDir\voxtower-core.exe"
    'Backup-Server.ps1'="$root\deploy\windows\Backup-Server.ps1"
    'Start-Server.ps1'="$root\deploy\windows\Start-Server.ps1"
}
foreach ($name in 'LICENSE','web/index.html','web/voxtower.js','nginx.conf','README.md'){ $win[$name]=$assets[$name] }
Write-VoxTowerServerZip $win "$outputDir\VoxTower-Server-Windows-x64.zip"
$webZip = "$outputDir\VoxTower-Web-V39.zip"
Compress-Archive -LiteralPath $assets['LICENSE'],$assets['web/voxtower.js'],$assets['web/index.html'] -DestinationPath $webZip -Force
Write-Output "Web bundle: $webZip"

# Ship the same set of editable examples alongside the standalone tutorial.
$examples = [ordered]@{
    'README.md'="$root\plugins\README.md"
    'make-style.cjs'="$root\plugins\make-style.cjs"
    'LICENSE'="$root\LICENSE"
}
foreach ($name in 'night','language','replies','chimes','board','board-signed','starwave','star-icons','arrival') {
    $examples["$name.voxpack"]="$root\plugins\$name.voxpack"
}
# Keep the two browser wallpapers identical to the images in the native theme.
$sample = Get-Content -Raw -Encoding UTF8 -LiteralPath "$root\plugins\starwave.voxpack" | ConvertFrom-Json
$art = New-Item -ItemType Directory -Force -Path "$outputDir\plugin-wallpapers"
foreach ($view in 'desktop','mobile') {
    $image = Join-Path $art.FullName "starwave-$view.webp"
    [IO.File]::WriteAllBytes($image, [Convert]::FromBase64String($sample.data.$view))
    $examples["wallpapers/starwave-$view.webp"] = $image
}
Write-VoxTowerServerZip $examples "$outputDir\VoxTower-Plugin-Examples.zip"
Copy-Item -LiteralPath $examples['README.md'] -Destination "$outputDir\PLUGIN-DEVELOPMENT.md" -Force
