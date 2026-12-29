param([int]$TestProcess,[string]$Folder)
$ErrorActionPreference='Stop'
$proc=Get-Process -Id $TestProcess
$values=@{}
$start=Get-Date
if($env:VOX_MEMORY_BACKGROUND -eq '1'){
 Add-Type -Name TestWindow -Namespace Vox -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool ShowWindowAsync(System.IntPtr hwnd, int mode);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool IsIconic(System.IntPtr hwnd);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern uint GetWindowThreadProcessId(System.IntPtr hwnd, out uint id);
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
public static extern System.IntPtr FindWindowEx(System.IntPtr parent, System.IntPtr after, string cls, string title);
public static System.IntPtr Find(uint pid) {
  System.IntPtr w=System.IntPtr.Zero;
  uint id;
  while((w=FindWindowEx(System.IntPtr.Zero,w,"FLUTTER_RUNNER_WIN32_WINDOW","VoxTower"))!=System.IntPtr.Zero) {
    GetWindowThreadProcessId(w,out id);
    if (id==pid) break;
  }
  return w;
}
'@
}
$lastTick=Get-Date
$lastCpu=$proc.TotalProcessorTime.TotalMilliseconds
while(!$proc.HasExited -and ((Get-Date)-$start).TotalSeconds -lt 550){
 $label=Get-Content -Path "$Folder/phase" -ErrorAction SilentlyContinue
 if($label -in 'minimize','restore' -and $env:VOX_MEMORY_BACKGROUND -eq '1' -and !(Test-Path "$Folder/$label")){
   $proc.Refresh()
   if($label -eq 'minimize'){
     $handle=[Vox.TestWindow]::Find($TestProcess)
     Write-Output "Test HWND=$handle default=$($proc.MainWindowHandle)"
   }
   [uint32]$owner=0
   [void][Vox.TestWindow]::GetWindowThreadProcessId($handle,[ref]$owner)
   if($owner -ne $TestProcess){ throw 'Test window not found' }
   $mode=if($label -eq 'minimize'){6}else{9}
   [void][Vox.TestWindow]::ShowWindowAsync($handle,$mode)
   for($i=0;$i -lt 30;$i++){
     Start-Sleep -Milliseconds 50
     if([Vox.TestWindow]::IsIconic($handle) -eq ($mode -eq 6)){
       Set-Content -Path "$Folder/$label" -Value OK
       break
     }
   }
 }
 if($label -in 'engine','lobby','voice','background','restored','rejoining','returned'){
   $c=Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -Filter "IDProcess=$TestProcess"
   if(!$c){break}
   $v=[math]::Round($c.WorkingSetPrivate/1MB,1)
   $values[$label]=@($values[$label]) + $v
   $proc.Refresh()
   if($proc.HasExited){break}
   $tick=Get-Date
   $cpu=$proc.TotalProcessorTime.TotalMilliseconds
   $pct=[math]::Round(100*($cpu-$lastCpu)/[math]::Max(1,($tick-$lastTick).TotalMilliseconds),2)
   $lastCpu=$cpu
   $lastTick=$tick
   Write-Output "$label private=$v commit=$([math]::Round($c.PrivateBytes/1MB,1)) cpu=$pct threads=$($c.ThreadCount) handles=$($c.HandleCount)"
 }
 Start-Sleep -Milliseconds 890
}
foreach($key in $values.Keys){$avg=($values[$key]|Measure-Object -Average).Average;Write-Output "$key average $([math]::Round($avg,1)) MiB"}
