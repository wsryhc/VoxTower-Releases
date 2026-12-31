[CmdletBinding()]
param(
 [string]$InputApk,
 [string]$OutputApk,
 [switch]$Initialize,
 [string]$Sdk = "$env:LOCALAPPDATA\Android\sdk",
 [string]$KeyHome = "$env:USERPROFILE\.android\VoxTower",
 [string]$LegacyStore = "$env:USERPROFILE\.android\debug.keystore"
)
$ErrorActionPreference='Stop'
$tool=(Get-ChildItem -LiteralPath "$Sdk\build-tools" -Directory | Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' -and [version]$_.Name -ge [version]'34.0.0' } | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1).FullName
$signer=Join-Path $tool 'apksigner.bat'
if (!(Test-Path $signer) -or !(Test-Path $LegacyStore)) {throw 'Missing Android build tools or original debug.keystore'}
$key=Join-Path $KeyHome 'voxtower.p12'
$pw=Join-Path $KeyHome 'password.dpapi'
$lineage=Join-Path $KeyHome 'signing.lineage'
$old=@('--ks',$LegacyStore,'--ks-key-alias','androiddebugkey','--ks-pass','env:VT_ANDROID_LEGACY')
$new=@('--ks',$key,'--ks-key-alias','voxtower','--ks-pass','env:VT_ANDROID_SIGN')
try {
 $env:VT_ANDROID_LEGACY=if ($env:VOXTOWER_ANDROID_LEGACY_PASSWORD) {$env:VOXTOWER_ANDROID_LEGACY_PASSWORD} else {'android'}
 if ($Initialize) {
    if ((Test-Path $key) -or (Test-Path $pw) -or (Test-Path $lineage)) {throw 'Refusing to replace existing signing material'}
    New-Item -ItemType Directory -Path $KeyHome -Force | Out-Null
    $random=New-Object byte[] 32
    $rng=[System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {$rng.GetBytes($random)} finally {$rng.Dispose()}
    $env:VT_ANDROID_SIGN=[Convert]::ToBase64String($random)
    ConvertTo-SecureString $env:VT_ANDROID_SIGN -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -LiteralPath $pw -Encoding ascii
    & keytool -genkeypair -alias voxtower -keystore $key -storetype PKCS12 -storepass:env VT_ANDROID_SIGN -keyalg RSA -keysize 3072 -sigalg SHA256withRSA -validity 12000 -dname 'CN=VoxTower Android Release'
    if ($LASTEXITCODE) {throw 'Key creation failed'}
    & $signer rotate --out $lineage --old-signer @old --new-signer @new
    if ($LASTEXITCODE) {throw 'Signing lineage generation failed'}
    Write-Output "Local signing material initialized: $KeyHome"
    return
 }
 if (!$InputApk -or !$OutputApk -or !(Test-Path $lineage)) {throw 'Provide APK paths and existing signing material. Never reinitialize for an existing app.'}
 $secret=if($env:VOXTOWER_ANDROID_PASSWORD){ConvertTo-SecureString $env:VOXTOWER_ANDROID_PASSWORD -AsPlainText -Force}else{Get-Content -LiteralPath $pw -Raw | ForEach-Object { ConvertTo-SecureString $_.Trim() }}
 $env:VT_ANDROID_SIGN=([System.Net.NetworkCredential]::new('voxtower',$secret)).Password
 $temp="$OutputApk.$PID.tmp"
 & $signer sign --out $temp --v4-signing-enabled false --rotation-min-sdk-version 33 --lineage $lineage @old --next-signer @new $InputApk
 if ($LASTEXITCODE){throw 'APK signing failed'}
 & $signer verify --verbose --print-certs $temp
 if ($LASTEXITCODE){throw 'APK verification failed'}
 Move-Item -LiteralPath $temp -Destination $OutputApk -Force
} finally {
 Remove-Item Env:\VT_ANDROID_SIGN,Env:\VT_ANDROID_LEGACY -ErrorAction SilentlyContinue
}
