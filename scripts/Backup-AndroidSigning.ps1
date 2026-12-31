# Creates a NEW directory on offline storage. Originals are never modified.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Destination,
    [string]$KeyHome = "$env:USERPROFILE\.android\VoxTower",
    [string]$LegacyStore = "$env:USERPROFILE\.android\debug.keystore",
    [SecureString]$Passphrase
)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd('\')
$target=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination).TrimEnd('\')
if ($target -eq $root -or $target.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $target)) {
    throw 'Choose a NEW folder on private offline storage outside the repository.'
}
$source=Join-Path $KeyHome 'voxtower.p12'
$lineage=Join-Path $KeyHome 'signing.lineage'
foreach ($p in $source,$LegacyStore,$lineage) {
    if (!(Test-Path -LiteralPath $p -PathType Leaf)) {throw "Missing signing file $p"}
}
$secret=Get-Content -LiteralPath (Join-Path $KeyHome 'password.dpapi') -Raw | ForEach-Object {ConvertTo-SecureString $_.Trim()}
if(!$Passphrase){
    $Passphrase=Read-Host 'New backup password (20+ printable ASCII characters)' -AsSecureString
    $confirm=Read-Host 'Repeat password' -AsSecureString
    if(([Net.NetworkCredential]::new('',$Passphrase)).Password -cne ([Net.NetworkCredential]::new('',$confirm)).Password){throw 'Passwords differ'}
}
try{
    $env:VT_BACKUP_DEST=([Net.NetworkCredential]::new('',$Passphrase)).Password
    if($env:VT_BACKUP_DEST -cnotmatch '^[!-~]{20,128}$'){throw 'Use 20-128 printable ASCII characters without spaces'}
    $env:VT_BACKUP_ORIGINAL=([Net.NetworkCredential]::new('',$secret)).Password
    $env:VT_BACKUP_OLD='android'
    New-Item -ItemType Directory -Path $target -ErrorAction Stop | Out-Null
    function Export-VoxTowerKey([string]$src,[string]$alias,[string]$passVar,[string]$name) {
        $dst=Join-Path $target $name
        & keytool -importkeystore -noprompt -srckeystore $src -srcalias $alias -srcstorepass:env $passVar -srckeypass:env $passVar -destkeystore $dst -deststoretype PKCS12 -deststorepass:env VT_BACKUP_DEST -destkeypass:env VT_BACKUP_DEST
        if($LASTEXITCODE){throw 'Export failed. Incomplete backup.'}
        & keytool -list -keystore $dst -storepass:env VT_BACKUP_DEST -alias $alias | Out-Null
        if($LASTEXITCODE){throw 'Backup verification failed.'}
    }
    Export-VoxTowerKey $source 'voxtower' 'VT_BACKUP_ORIGINAL' 'voxtower.p12'
    Export-VoxTowerKey $LegacyStore 'androiddebugkey' 'VT_BACKUP_OLD' 'legacy.p12'
    Copy-Item -LiteralPath $lineage -Destination (Join-Path $target 'signing.lineage')
    Write-Output 'Backup complete. Keep all three files and store the password separately.'
}finally{
    Remove-Item Env:\VT_BACKUP_DEST,Env:\VT_BACKUP_ORIGINAL,Env:\VT_BACKUP_OLD -ErrorAction SilentlyContinue
}
