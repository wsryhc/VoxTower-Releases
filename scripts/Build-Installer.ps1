[CmdletBinding()]
param([switch]$Preview,[string]$Compiler = $env:ISCC_EXE)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (!$Compiler) { $Compiler = (Get-Command ISCC.exe -ErrorAction Stop).Source }
$outDir = Join-Path $root 'dist'
if($Preview){$outDir = Join-Path $outDir 'V39-test'}
$zip = Join-Path $outDir 'VoxTower-Windows.zip'
$version = (Select-String -LiteralPath "$root\apps\client\pubspec.yaml" -Pattern '^version:\s+(\d+\.\d+\.\d+)\+').Matches.Groups[1].Value
if (!$version) { throw 'Missing app version' }
$stage = Join-Path "$outDir" ('installer-' + [guid]::NewGuid().ToString('N'))
Add-Type -AssemblyName System.IO.Compression.FileSystem
try {
    # Package only the release ZIP allowlist, never a user's installation.
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $stage)
    $exe = Get-Item -LiteralPath "$stage\client\voxtower.exe"
    if (!$exe.VersionInfo.ProductVersion.StartsWith("$version+")) {
        throw "Build the V$version public ZIP first. Found $($exe.VersionInfo.ProductVersion)"
    }
    if (!(Select-String -LiteralPath "$stage\web\index.html" -SimpleMatch "Web V$($version.Split('.')[-1])<")) { throw 'Web version mismatch' }
    # Track this marker like other installed files, including on uninstall.
    Set-Content -LiteralPath "$stage\installed.ini" -Encoding ascii -Value @('[VoxTower]', "Version=$version")
    & $Compiler /Qp "/DAppVersion=$version" "/DBundle=$stage" "/DAppIcon=$root\apps\client\windows\runner\resources\app_icon.ico" "/DDestination=$outDir" "$PSScriptRoot\VoxTower.iss"
    if ($LASTEXITCODE) { throw "Inno Setup failed ($LASTEXITCODE)" }
    Get-Item -LiteralPath "$outDir\VoxTower-Setup-x64.exe" | Select-Object FullName,Length
} finally {
    if ((Split-Path -Parent $stage) -eq "$outDir" -and (Split-Path -Leaf $stage) -match '^installer-[a-f0-9]{32}$' -and (Test-Path -LiteralPath $stage)) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
