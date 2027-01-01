[CmdletBinding()]
param([switch]$Preview,[switch]$Development)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dest=Join-Path $root 'dist'
if($Preview){$dest=Join-Path $dest 'V39-test'}
if($Development){$dest=Join-Path $dest 'android-development'}
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem
Push-Location "$root\apps\client"
try {
    $targets = [ordered]@{'arm64-v8a'='android-arm64';'armeabi-v7a'='android-arm';'x86_64'='android-x64';'universal'='android-arm,android-arm64,android-x64'}
    foreach ($abi in $targets.Keys) {
        $target = $targets[$abi]
        $out = if ($abi -eq 'universal') {'VoxTower-Android.apk'} else {"VoxTower-Android-$abi.apk"}
        # Windows may briefly keep R8's classes.dex locked between ABI builds.
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            flutter --no-version-check build apk --release --target-platform $target --no-pub --target lib/main.dart
            if ($LASTEXITCODE -eq 0) { break }
            if ($attempt -eq 3) { throw "Android build failed for $abi" }
            Start-Sleep -Seconds 5
        }
        $apk = (Resolve-Path 'build/app/outputs/flutter-apk/app-release.apk').Path
        $z = [IO.Compression.ZipFile]::OpenRead($apk)
        try {
            $libs = @($z.Entries.FullName -match '^lib/')
            $expected = if ($abi -eq 'universal') { @('arm64-v8a','armeabi-v7a','x86_64') } else { @($abi) }
            $actual = @($libs | ForEach-Object { $_.Split('/')[1] } | Sort-Object -Unique)
            if (Compare-Object -ReferenceObject $expected -DifferenceObject $actual) { throw "Incorrect ABIs in $abi APK: $actual" }
            foreach ($arch in $expected) {
                foreach ($lib in 'app','flutter','jingle_peerconnection_so','voicefilter','dartjni') {
                    if ("lib/$arch/lib$lib.so" -notin $libs) { throw "Missing $lib in $arch" }
                }
            }
        } finally { $z.Dispose() }
        if($Development){ Copy-Item -LiteralPath $apk -Destination "$dest\$out" -Force }
        else { & "$PSScriptRoot\Sign-Android.ps1" -InputApk $apk -OutputApk "$dest\$out" }
        Write-Output "Verified $out"
    }
} finally { Pop-Location }
