[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Domain,
    [string]$MasterFile,
    [switch]$Scheduled,
    [ValidateRange(1,999)][int]$Keep = 7,
    [ValidateRange(1,9999)][int]$Days = 30,
    [ValidateRange(1,999999)][int]$MaxMiB = 2048
)
$ErrorActionPreference='Stop'
$Domain=$Domain.ToLowerInvariant()
if ($Domain.Length -gt 253 -or $Domain -notmatch '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$'){
    throw 'Expected a DNS name only'
}
$base=Join-Path $env:LOCALAPPDATA "VoxTower-Server\$Domain"
$exe=Join-Path $PSScriptRoot 'voxtower-core.exe'
$station=Join-Path $base 'station'
$vault=Join-Path $base 'backups'
$pass=Join-Path $base 'backup.pass'
if ($MasterFile) { $env:VOX_MASTER_FILE=(Resolve-Path -LiteralPath $MasterFile).Path }
if (!(Test-Path -LiteralPath "$station\channels.json" -PathType Leaf)) {throw 'Station not found in this Windows account'}
New-Item -ItemType Directory -Path $vault -Force | Out-Null
$guard=[IO.File]::Open((Join-Path $base 'backup.lock'),'OpenOrCreate','ReadWrite','None')
try {
    if (!(Test-Path -LiteralPath $pass)) {
        if (Get-ChildItem -LiteralPath $vault -File -Filter '*.age') { throw 'Recover the existing backup.pass first' }
        & $exe -init-master $pass
        if ($LASTEXITCODE) {throw 'Cannot create backup password file'}
        Write-Output "Keep a separate private copy of $pass"
    }
    $prefix=if ($Scheduled){'auto'}else{'manual'}
    $id=[DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fffffff')
    $output=Join-Path $vault "$prefix-$id.age"
    for ($attempt=1;$attempt -le 3;$attempt++){
        & $exe -station-dir $station -backup $output -backup-pass-file $pass
        if ($LASTEXITCODE -eq 0) {break}
        if ($attempt -eq 3) {throw 'Station snapshot failed'}
        Start-Sleep -Seconds 1
    }
    Write-Output "Verified station archive: $output"
    if ($Scheduled) {
        $total=(Get-Item -LiteralPath $output).Length
        $count=1
        $cutoff=[DateTime]::UtcNow.AddDays(-$Days)
        $previous=Get-ChildItem -LiteralPath $vault -File -Filter 'auto-*.age' | Where-Object {
            $_.FullName -ne $output -and $_.Name -cmatch '^auto-\d{8}-\d{6}-\d{7}\.age$' -and !($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
        } | Sort-Object Name -Descending
        foreach ($item in $previous) {
            if ($count -ge $Keep -or $item.LastWriteTimeUtc -lt $cutoff -or ($total+$item.Length) -gt ($MaxMiB*1MB)){
                Remove-Item -LiteralPath $item.FullName
            } else {
                $total+=$item.Length
                $count++
            }
        }
    }
} finally { $guard.Dispose() }
