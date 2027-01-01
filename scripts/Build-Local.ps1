[CmdletBinding()]
param([switch]$Preview, [switch]$Android, [switch]$SkipBuild, [switch]$WebOnly, [switch]$SideBySide)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outputDir = Join-Path $root 'dist'
if ($Preview) { $outputDir = Join-Path $outputDir 'V39-test' }
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$dest = Join-Path $outputDir 'VoxTower-local'
if ($SideBySide) {
    $dest = Join-Path $outputDir 'VoxTower-V39'
}
function Assert-ToolSuccess([string]$stage) {
    if ($LASTEXITCODE -ne 0) { throw "$stage failed with exit code $LASTEXITCODE" }
}
if (-not $SkipBuild -and -not $WebOnly) {
    $go = Join-Path $root '.tools\go\bin\go.exe'
    if (!(Test-Path -LiteralPath $go)) { $go = 'go' }
    Push-Location (Join-Path $root 'server\core')
    try {
        & $go test -buildvcs=false ./...
        Assert-ToolSuccess 'Go tests'
        & $go build -trimpath -ldflags '-s -w' -buildvcs=false -o "$outputDir\voxtower-core.exe" .
        Assert-ToolSuccess 'Go build'
    } finally { Pop-Location }
    Push-Location (Join-Path $root 'apps\client')
    try {
        flutter pub get
        Assert-ToolSuccess 'Flutter dependencies'
        flutter analyze --no-pub
        Assert-ToolSuccess 'Dart analysis'
        flutter test --no-pub
        Assert-ToolSuccess 'Flutter tests'
        flutter build windows --release --no-pub
        Assert-ToolSuccess 'Windows build'
        if ($Android) {
            & "$PSScriptRoot\Build-Android.ps1" -Preview:$Preview
        }
    } finally { Pop-Location }
}
if (-not $SkipBuild) {
    & "$PSScriptRoot\Build-Web.ps1"
}
$client = Join-Path $root 'apps\client\build'
if (-not $WebOnly) {
    # Flutter writes production and test entry points to the same Release directory.
    $snapshot = Join-Path $client 'windows\x64\runner\Release\data\app.so'
    $data = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($snapshot))
    if ($data -match 'VOX_(MEMORY_TEST|FILE_TEST|STATION_FIXTURE|BRIDGE_REPORT|OUTPUT_FIXTURE|PATH_REPORT)') {
        throw 'Windows Release contains a test runner. Rebuild with --target lib/main.dart before packaging.'
    }
    $data = $null
}
New-Item -ItemType Directory -Force -Path "$dest\client","$dest\web" | Out-Null
if (-not $WebOnly) {
    Copy-Item -Path "$client\windows\x64\runner\Release\*" -Destination "$dest\client" -Recurse -Force
    $coreSource = "$outputDir\voxtower-core.exe"
    $coreDest = "$dest\client\voxtower-core.exe"
    # An unchanged coordinator may be serving a live room.
    if (!(Test-Path -LiteralPath $coreDest) -or
        (Get-FileHash -LiteralPath $coreSource).Hash -ne (Get-FileHash -LiteralPath $coreDest).Hash) {
        Copy-Item -LiteralPath $coreSource -Destination $coreDest -Force
    }
    Copy-Item -LiteralPath "$PSScriptRoot\Start-Local.cmd" -Destination $dest -Force
}
New-Item -ItemType Directory -Force -Path "$dest\plugins" | Out-Null
Copy-Item -LiteralPath "$root\plugins\README.md","$root\plugins\quick-replies.json" -Destination "$dest\plugins" -Force
$packs=Get-ChildItem -LiteralPath "$root\plugins" -Filter '*.voxpack' -File
foreach ($pack in $packs) { Copy-Item -LiteralPath $pack.FullName -Destination "$dest\plugins" -Force }
Copy-Item -LiteralPath "$root\plugins\make-sounds.cjs","$root\plugins\make-board.cjs","$root\plugins\make-style.cjs" -Destination "$dest\plugins" -Force
Copy-Item -LiteralPath "$PSScriptRoot\Register-Packs.cmd","$PSScriptRoot\Measure-Voice.cmd","$root\apps\client\native\notices\RNNoise.txt" -Destination $dest -Force
Copy-Item -LiteralPath "$root\README.md","$root\LICENSE","$root\GUIDE.md" -Destination $dest -Force
Copy-Item -LiteralPath "$root\ROADMAP.md" -Destination $dest -Force
New-Item -ItemType Directory -Force -Path "$dest\deploy\baota" | Out-Null
Copy-Item -LiteralPath "$root\deploy\SELF-HOSTING.md" -Destination "$dest\deploy" -Force
Copy-Item -LiteralPath "$root\deploy\baota\README.md" -Destination "$dest\deploy\baota" -Force
Copy-Item -LiteralPath "$client\site\voxtower.js","$client\site\index.html" -Destination "$dest\web" -Force
# The Flutter output is an intermediate APK. Only Build-Android may produce distribution APKs.
if ($Android -and !(Test-Path -LiteralPath "$outputDir\VoxTower-Android.apk")) {
    throw 'Missing Android package. Run Build-Android.ps1 first.'
}
# Never package stale Flutter Web assets left in a previously used web root.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zipPath = Join-Path $outputDir 'VoxTower-local.zip'
$stream = [IO.File]::Create("$zipPath.tmp")
try {
    $archive = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $files = @('Start-Local.cmd','README.md','web/index.html','web/voxtower.js','plugins/README.md','plugins/quick-replies.json')
        $files += @('LICENSE','GUIDE.md','ROADMAP.md','deploy/baota/README.md','deploy/SELF-HOSTING.md','Register-Packs.cmd','Measure-Voice.cmd','RNNoise.txt','plugins/make-sounds.cjs','plugins/make-board.cjs','plugins/make-style.cjs')
        $files += $packs | ForEach-Object { "plugins/$($_.Name)" }
        $files += Get-ChildItem -LiteralPath "$dest\client" -Recurse -File | ForEach-Object {
            $_.FullName.Substring($dest.Length + 1).Replace('\','/')
        }
        foreach ($name in $files) {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $dest $name), $name) | Out-Null
        }
    } finally { $archive.Dispose() }
} finally { $stream.Dispose() }
Move-Item -LiteralPath "$zipPath.tmp" -Destination $zipPath -Force
Write-Output "Local bundle: $dest\Start-Local.cmd"

# Public archives are built from an explicit allowlist, never a user's installation directory.
if ($SideBySide -and -not $WebOnly) {
    $publicPath = Join-Path $outputDir 'VoxTower-Windows.zip'
    $publicFiles = @('Start-Local.cmd','Register-Packs.cmd','RNNoise.txt','web/index.html','web/voxtower.js',
        'plugins/board-signed.voxpack','plugins/chimes.voxpack','plugins/language.voxpack',
        'plugins/night.voxpack','plugins/replies.voxpack','plugins/arrival.voxpack','plugins/starwave.voxpack','plugins/star-icons.voxpack',
        'client/voxtower.exe','client/voxtower-core.exe','client/dartjni.dll','client/native_assets.json',
        'client/flutter_windows.dll','client/flutter_webrtc_plugin.dll','client/libwebrtc.dll',
        'client/data/app.so','client/data/icudtl.dat','client/data/flutter_assets/AssetManifest.bin',
        'client/data/flutter_assets/FontManifest.json','client/data/flutter_assets/NativeAssetsManifest.json',
        'client/data/flutter_assets/NOTICES.Z','client/data/flutter_assets/fonts/MaterialIcons-Regular.otf',
        'client/data/flutter_assets/shaders/ink_sparkle.frag','client/data/flutter_assets/shaders/stretch_effect.frag')
    $runtime = "$client\windows\x64\runner\Release"
    foreach ($item in Get-ChildItem -LiteralPath $runtime -Recurse -File) {
        $name = 'client/' + $item.FullName.Substring($runtime.Length + 1).Replace('\','/')
        if ($name -notin $publicFiles) { throw "Review new runtime dependency before release: $name" }
    }
    $stream = [IO.File]::Create("$publicPath.tmp")
    try {
        $z = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create)
        try {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, "$root\LICENSE", "LICENSE") | Out-Null
            foreach ($name in $publicFiles) {
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, (Join-Path $dest $name), $name) | Out-Null
            }
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, "$PSScriptRoot\release-readme.md", 'README.md') | Out-Null
        } finally { $z.Dispose() }
    } finally { $stream.Dispose() }
    Move-Item -LiteralPath "$publicPath.tmp" -Destination $publicPath -Force
}
