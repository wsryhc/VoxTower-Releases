[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Temporary','Station')][string]$Mode,
    [Parameter(Mandatory=$true)][string]$Domain,
    [ValidateRange(1024,65535)][int]$StunPort=3478,
    [ValidateRange(1024,65535)][int]$MediaPort=18988,
    [string]$MediaIP,
    [string]$MasterFile,
    [string]$AdminTotpFile,
    [switch]$Check
)
$ErrorActionPreference='Stop'
$Domain=$Domain.ToLowerInvariant()
if($Domain.Length -gt 253 -or $Domain -notmatch '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$'){
    throw 'Expected a DNS name only, e.g. voice.example.com'
}
if($Mode -eq 'Station' -and $MediaPort -eq $StunPort){throw 'Select two different UDP ports'}
if($MediaIP -and ([Net.IPAddress]::Parse($MediaIP)).AddressFamily -ne 'InterNetwork'){throw 'Expected an IPv4 address'}
$exe=Join-Path $PSScriptRoot 'voxtower-core.exe'
$web=Join-Path $PSScriptRoot 'web'
foreach($file in $exe,"$web\index.html","$web\voxtower.js"){
    if(!(Test-Path -LiteralPath $file -PathType Leaf)){throw "Missing $file"}
}
$homeDir=Join-Path $env:LOCALAPPDATA "VoxTower-Server\$Domain"
$hostFile=Join-Path $homeDir 'host.key'
$dataDir=Join-Path $homeDir 'station'
if($MasterFile){$env:VOX_MASTER_FILE=(Resolve-Path -LiteralPath $MasterFile).Path}
if($AdminTotpFile){$env:VOX_ADMIN_TOTP_FILE=(Resolve-Path -LiteralPath $AdminTotpFile).Path}
$launch=@('-public',"https://$Domain",'-listen','127.0.0.1:18987','-web',$web,'-host-key-file',$hostFile,'-stun-port',"$StunPort")
if($Mode -eq 'Station'){
    $launch+=@('-station-dir',$dataDir,'-media-port',"$MediaPort")
    if($MediaIP){$launch+=@('-media-ip',$MediaIP)}
}
Write-Output "Mode: $Mode. Private state: $homeDir"
if($Check){Write-Output ($launch -join ' ');return}
New-Item -ItemType Directory -Path $homeDir -Force | Out-Null
if(!(Test-Path -LiteralPath $hostFile)){
    & $exe -init-key -host-key-file $hostFile
    if($LASTEXITCODE){throw 'Key initialization failed'}
}
& $exe @launch
if($LASTEXITCODE){throw "Server failed with exit code $LASTEXITCODE"}
