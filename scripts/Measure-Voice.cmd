@echo off
setlocal
echo VoxTower - 10 samples of the private working set and CPU use
echo CPU is relative to one logical processor. Compare identical voice and window conditions.
echo PrivateMiB is the mean, PeakMiB is the largest sampled value.
echo CommitMiB measures committed private memory. Do not add it to PrivateMiB.
powershell.exe -NoProfile -Command "$ErrorActionPreference='Stop';$r=foreach($i in 1..10){$s=Get-CimInstance Win32_PerfRawData_PerfProc_Process -Filter 'Name LIKE ''voxtower%%'' OR Name LIKE ''ts3client%%''';foreach($p in $s){[pscustomobject]@{Process=$p.Name;PID=$p.IDProcess;MiB=$p.WorkingSetPrivate/1MB;CPU=$p.PercentProcessorTime;Clock=$p.Timestamp_Sys100NS;Commit=$p.PrivateBytes/1MB}};Start-Sleep -Seconds 1};$r|Group-Object PID|ForEach-Object{$g=@($_.Group);$span=$g[-1].Clock-$g[0].Clock;$pct=if($span -gt 0){[math]::Round(100*($g[-1].CPU-$g[0].CPU)/$span,2)};[pscustomobject]@{Process=$g[0].Process;PID=$_.Name;PrivateMiB=[math]::Round(($g|Measure-Object MiB -Average).Average,1);PeakMiB=[math]::Round(($g|Measure-Object MiB -Maximum).Maximum,1);CommitMiB=[math]::Round(($g|Measure-Object Commit -Average).Average,1);CPUperCorePct=$pct}}|Format-Table -AutoSize"
pause
endlocal
