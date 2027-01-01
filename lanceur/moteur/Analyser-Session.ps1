# Analyser-Session.ps1 - plain-English telemetry summarizer for archstoneForAmd.
# Reads the latest jeu-*.out / jeu-*.err pair from donnees\journaux\, diagnoses FPS, FSR 4/FG,
# HUD masking, VRAM/RAM pressure, shader compiles, and hitch causes, saves donnees\journaux\session-summary.txt,
# and optionally copies a privacy-scrubbed GitHub issue block to the clipboard (-Copy).
param(
 [string]$Racine='',
 [string]$Log='',
 [switch]$Copy,
 [switch]$Markdown
)
$ErrorActionPreference='Stop'
if(!$Racine){ $Racine=Split-Path -Parent $PSScriptRoot }
$Don=Join-Path $Racine 'donnees'
$Journaux=Join-Path $Don 'journaux'
if(!(Test-Path -LiteralPath $Journaux -PathType Container)){
 Write-Error "Logs folder not found: $Journaux"
 exit 1
}

if($Log){
 if(!(Test-Path -LiteralPath $Log -PathType Leaf)){ Write-Error "Log file not found: $Log"; exit 1 }
 $outFile = Get-Item -LiteralPath $Log
} else {
 $allOut = @(Get-ChildItem -LiteralPath $Journaux -Filter 'jeu-*.out' -File | Sort-Object LastWriteTime -Descending)
 if(!$allOut.Count){ Write-Error "No jeu-*.out logs found in $Journaux"; exit 1 }
 # Prefer the latest real gameplay session (> 100 KB) over short boot tests if one exists
 $outFile = $allOut | Where-Object { $_.Length -gt 100KB } | Select-Object -First 1
 if(!$outFile){ $outFile = $allOut | Where-Object { $_.Length -gt 40KB } | Select-Object -First 1 }
 if(!$outFile){ $outFile = $allOut[0] }
}
$errPath = $outFile.FullName -replace '\.out$','.err'
$hasErr  = Test-Path -LiteralPath $errPath -PathType Leaf

function Read-LinesShared([string]$Path){
 $list = New-Object Collections.Generic.List[string]
 $fs = [IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
 try{
  $sr = New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  try{
   while(($ln = $sr.ReadLine()) -ne $null){ $list.Add($ln) }
  }finally{ $sr.Dispose() }
 }finally{ $fs.Dispose() }
 return $list.ToArray()
}

$outLines = Read-LinesShared $outFile.FullName
$errLines = if($hasErr){ Read-LinesShared $errPath }else{ @() }

# --- System & GPU ---
$gpuInfo = 'Unknown'
try{
 $gpuInfo = (@(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.Name -notmatch 'Basic Display|Indirect' } | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" }) | Sort-Object) -join '; '
}catch{}
$osVer = ''
try{ $osVer = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption }catch{}

# --- Parse .out telemetry ---
$fsrRuntime='Not loaded'; $fsrUpscaler='None'; $fsrFg='Off'; $fsrSwapchain='None'
$fsrHudStatus='Not checked'; $fsrHudCanvas=''; $fsrHudProbe=''
$vramLine=''; $smallVram=$false; $gcTrigger=''
$ramStartLine=''; $minFreeRamMB = [int]::MaxValue; $totalRamMB = 0
$warmupLine=''; $reserveLine=''
$flatVolShown=0; $playedLoaded=0; $playedSaved=0
$slowByType=@{}
$sfTotal=0; $sfCompile=0; $sfUnexp=0; $sfIdle=0; $sfCpu=0; $sfUpload=0
$sfMaxMs=0.0; $sfMaxUnexpMs=0.0

foreach($l in $outLines){
 if($l -match '^FSR:\s*(.+)$'){ $fsrRuntime = $Matches[1].Trim() }
 elseif($l -match '^Super resolution:\s*(AMD FSR [0-9].+)$'){ $fsrUpscaler = $Matches[1].Trim() }
 elseif($l -match '^Frame generation:\s*(FSR ready.+)$'){ $fsrFg = $Matches[1].Trim() }
 elseif($l -match '^Frame generation:\s*(FSR swapchain.+)$'){ $fsrSwapchain = $Matches[1].Trim() }
 elseif($l -match '^Frame generation:\s*FSR HUD composite probe:\s*(.+)$'){ $fsrHudProbe = $Matches[1].Trim() }
 elseif($l -match '^Frame generation:\s*FSR HUD from the interface canvas at (.+)$'){ $fsrHudCanvas = $Matches[1].Trim(); if($fsrHudStatus -eq 'Not checked'){ $fsrHudStatus = "Detected ($fsrHudCanvas)" } }
 elseif($l -match '^Frame generation:\s*FSR HUD canvas copied (.+)$'){ $fsrHudStatus = "ACTIVE - copied $($Matches[1].Trim())" }
 elseif($l -match 'no FSR HUD canvas seen'){ $fsrHudStatus = 'MISSING (HUD masking inactive - may flicker)' }
 elseif($l -match '^Video memory:\s*(.+)$'){ $vramLine = $Matches[1].Trim(); if($l -match 'short of video memory'){ $smallVram = $true } }
 elseif($l -match '^Texture collector:\s*(.+)$'){ $gcTrigger = $Matches[1].Trim() }
 elseif($l -match '^PC memory:\s*(.+)$'){
  $ramStartLine = $Matches[1].Trim()
  if($l -match '(\d+) MiB of the PC''s (\d+) MiB'){
   $totalRamMB = [int]$Matches[2]
   if([int]$Matches[1] -lt $minFreeRamMB){ $minFreeRamMB = [int]$Matches[1] }
  }
 }
 elseif($l -match '^PC memory \(flip \d+\):.*system has (\d+) MiB of (\d+) MiB left'){
  $freeMB = [int]$Matches[1]; $totalRamMB = [int]$Matches[2]
  if($freeMB -lt $minFreeRamMB){ $minFreeRamMB = $freeMB }
 }
 elseif($l -match '^Pipeline warmup:\s*(.+)$'){ $warmupLine = $Matches[1].Trim() }
 elseif($l -match '^Shader reserve:\s*at the start (.+)$'){ $reserveLine = $Matches[1].Trim() }
 elseif($l -match '^Flat volumes:'){ $flatVolShown++ }
 elseif($l -match 'Played pipelines:\s*(\d+)\s*loaded'){ $playedLoaded = [int]$Matches[1] }
 elseif($l -match 'Played pipelines:\s*(\d+)\s*kept'){ $playedSaved += [int]$Matches[1] }

 if($l -match 'SLOW (\S+) ([0-9.]+) ms'){
  $k = $Matches[1]; $ms = [double]$Matches[2]
  if(!$slowByType.ContainsKey($k)){ $slowByType[$k] = @(0, 0.0, 0.0) }
  $slowByType[$k][0]++
  $slowByType[$k][1] += $ms
  if($ms -gt $slowByType[$k][2]){ $slowByType[$k][2] = $ms }

  if($k -eq 'Frame'){
   $sfTotal++
   if($ms -gt $sfMaxMs){ $sfMaxMs = $ms }
   $id = if($l -match 'idle=([0-9.]+)'){ [double]$Matches[1] }else{ 0.0 }
   $cp = if($l -match 'cpu=([0-9.]+)'){ [double]$Matches[1] }else{ 0.0 }
   $cm = if($l -match 'compile=([0-9.]+)'){ [double]$Matches[1] }else{ 0.0 }
   $up = if($l -match 'upload_wait=([0-9.]+)'){ [double]$Matches[1] }else{ 0.0 }
   $rem = $ms - $id - $cp
   if($cm -gt 20.0){ $sfCompile++ }
   elseif($rem -gt 30.0){ $sfUnexp++; if($rem -gt $sfMaxUnexpMs){ $sfMaxUnexpMs = $rem } }
   elseif($id -gt $ms * 0.5){ $sfIdle++ }
   elseif($up -gt 15.0){ $sfUpload++ }
   else{ $sfCpu++ }
  }
 }
}

# --- Parse .err telemetry (FPS, hooks, speed) ---
$fpsVals = New-Object Collections.Generic.List[double]
$speedVals = New-Object Collections.Generic.List[double]
$hooks = [ordered]@{ detteTemps=$false; copieJeu=$false; ombres=$false; gameMenu=$false }
foreach($l in $errLines){
 if($l -match '^\[greffe2\] fps=([0-9.]+)'){
  $v = [double]$Matches[1]
  # Exclude 200+ FPS loading/menu spikes when computing gameplay FPS distribution
  if($v -gt 1.0 -and $v -lt 200.0){ $fpsVals.Add($v) }
 }
 if($l -match '\[dette-temps\].*posee'){ $hooks.detteTemps = $true }
 if($l -match '\[copie-jeu\].*posee'){ $hooks.copieJeu = $true }
 if($l -match '\[ombres\].*pose'){ $hooks.ombres = $true }
 if($l -match '\[scene-guard\].*game-menu=1'){ $hooks.gameMenu = $true }
 if($l -match 'vitesse=([0-9.]+)'){
  $sp = [double]$Matches[1]
  if($sp -gt 0.0){ $speedVals.Add($sp) }
 }
}

function Get-Percentile([double[]]$arr,[double]$p){
 if(!$arr -or !$arr.Count){ return 0.0 }
 $s = $arr | Sort-Object
 $idx = [math]::Min($s.Count - 1, [math]::Max(0, [int][math]::Floor(($s.Count - 1) * $p)))
 return [math]::Round($s[$idx], 1)
}
$fpsArr = $fpsVals.ToArray()
$fpsMed = Get-Percentile $fpsArr 0.50
$fpsP10 = Get-Percentile $fpsArr 0.10
$fpsP90 = Get-Percentile $fpsArr 0.90
$speedArr = $speedVals.ToArray()
$speedMed = if($speedArr.Count -gt 0){ $s=$speedArr|Sort-Object; [math]::Round($s[[int][math]::Floor(($s.Count-1)*0.5)],3) }else{ 0.0 }
$fgMult = if($fsrFg -match 'FSR ready'){ 2 }else{ 1 }

# --- Plain-English Verdict & Advice ---
$advice = New-Object Collections.Generic.List[string]
if($minFreeRamMB -lt 2048){
 $advice.Add("CRITICAL RAM PRESSURE: System dropped to $minFreeRamMB MiB free RAM. Close heavy browsers/apps before playing to prevent 200-750 ms Windows pagefile stalls.")
}
if($smallVram){
 $advice.Add("LOW VRAM MODE TRIGGERED: GPU budget started low, retiring texture pools & skipping warmup. Close GPU-heavy apps (Chrome HW accel, streams, Wallpaper Engine) before launch.")
}
if($fsrHudStatus -like 'MISSING*'){
 $advice.Add("FSR HUD MASKING INACTIVE: Update to the latest archstoneForAmd build so the 3840x2160 HUD canvas is auto-detected (eliminates HUD flickering with Frame Gen).")
}
if($fsrRuntime -eq 'Not loaded'){
 $advice.Add("AMD FSR 4/3.1 DLLs NOT INSTALLED: Run moteur\Installer-AMD-FSR4.ps1 to enable AMD FSR 4.1.2 upscaling and FSR 4.0.2 Frame Generation.")
}
if($slowByType.ContainsKey('CreateComputePipeline') -and $slowByType['CreateComputePipeline'][1] -gt 500){
 $advice.Add("COMPUTE SHADER STALLS DETECTED: Run moteur\Shaders.ps1 -CheckOnly -AutoFix to check static shader health.")
}
if($speedArr.Count -ge 3 -and $speedMed -lt 0.85){
 $advice.Add("SLOW-MOTION DETECTED (median vitesse=$speedMed): Verify [dette-temps] hook is active.")
}
if(!$advice.Count){
 $advice.Add("Session looks healthy! No major VRAM, RAM, shader, or hook issues detected.")
}

# --- Build Report ---
$sb = New-Object Text.StringBuilder
[void]$sb.AppendLine("======================================================================")
[void]$sb.AppendLine("  archstoneForAmd - Session Telemetry Summary")
[void]$sb.AppendLine("======================================================================")
[void]$sb.AppendLine("Log file    : $($outFile.Name) ($([math]::Round($outFile.Length/1KB,1)) KiB, $($outFile.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')))")
[void]$sb.AppendLine("GPU         : $gpuInfo")
if($osVer){ [void]$sb.AppendLine("OS          : $osVer") }
[void]$sb.AppendLine("")
[void]$sb.AppendLine("[AMD FSR & Frame Generation]")
[void]$sb.AppendLine("  Runtime     : $fsrRuntime")
[void]$sb.AppendLine("  Upscaler    : $fsrUpscaler")
[void]$sb.AppendLine("  Frame Gen   : $fsrFg" + $(if($fsrSwapchain -ne 'None'){" ($fsrSwapchain)"}else{''}))
[void]$sb.AppendLine("  HUD Masking : $fsrHudStatus")
if($fsrHudProbe){ [void]$sb.AppendLine("  HUD Probe   : $fsrHudProbe") }
[void]$sb.AppendLine("")
[void]$sb.AppendLine("[Performance & Pacing]")
if($fpsArr.Count -gt 0){
 [void]$sb.AppendLine("  Native FPS  : median $fpsMed fps (p10=$fpsP10, p90=$fpsP90 across $($fpsArr.Count) gameplay intervals)")
 if($fgMult -gt 1){ [void]$sb.AppendLine("  Displayed   : ~$([math]::Round($fpsMed * $fgMult,0)) fps estimated (2x FSR Frame Gen)") }
} else {
 [void]$sb.AppendLine("  Native FPS  : no in-world gameplay samples recorded (boot/menu session)")
}
if($speedArr.Count -gt 0){
 [void]$sb.AppendLine("  Game Speed  : median=$speedMed across $($speedArr.Count) samples (1.000 = normal)")
}
[void]$sb.AppendLine("  Slow Frames : $sfTotal total (max $([math]::Round($sfMaxMs,1)) ms)")
if($sfTotal -gt 0){
 [void]$sb.AppendLine("    - Shader compiles (>20ms)    : $sfCompile")
 [void]$sb.AppendLine("    - Paging / Swapchain (>30ms) : $sfUnexp" + $(if($sfUnexp -gt 0){" (max $([math]::Round($sfMaxUnexpMs,1)) ms)"}else{''}))
 [void]$sb.AppendLine("    - Texture / Upload waits     : $sfUpload")
 [void]$sb.AppendLine("    - Game / Loading idle (>50%) : $sfIdle")
 [void]$sb.AppendLine("    - Other CPU hitches          : $sfCpu")
}
if($slowByType.Count -gt 0){
 [void]$sb.AppendLine("")
 [void]$sb.AppendLine("[Top Slow Events]")
 foreach($k in ($slowByType.Keys | Sort-Object { -$slowByType[$_][1] } | Select-Object -First 8)){
  $v = $slowByType[$k]
  [void]$sb.AppendLine(('  {0,-24} count={1,4}  total={2,8:N1} ms  max={3,7:N1} ms' -f $k,$v[0],$v[1],$v[2]))
 }
}
[void]$sb.AppendLine("")
[void]$sb.AppendLine("[Memory, Shaders & Hooks]")
if($vramLine){ [void]$sb.AppendLine("  VRAM Budget : $vramLine") }
if($gcTrigger){ [void]$sb.AppendLine("  Texture GC  : $gcTrigger") }
if($ramStartLine){ [void]$sb.AppendLine("  RAM Start   : $ramStartLine") }
if($minFreeRamMB -lt [int]::MaxValue){ [void]$sb.AppendLine("  Min Free RAM: $minFreeRamMB MiB" + $(if($totalRamMB -gt 0){" of $totalRamMB MiB"}else{''})) }
if($warmupLine){ [void]$sb.AppendLine("  Warmup      : $warmupLine") }
if($reserveLine){ [void]$sb.AppendLine("  Reserve     : $reserveLine") }
[void]$sb.AppendLine("  FlatVolumes : $flatVolShown 2D-for-3D volume substitutions logged")
if($playedLoaded -gt 0 -or $playedSaved -gt 0){ [void]$sb.AppendLine("  PlayedCache : loaded=$playedLoaded, newly saved=$playedSaved") }
[void]$sb.AppendLine("  Hooks       : dette-temps=$([int]$hooks.detteTemps) copie-jeu=$([int]$hooks.copieJeu) ombres=$([int]$hooks.ombres) game-menu=$([int]$hooks.gameMenu)")
[void]$sb.AppendLine("")
[void]$sb.AppendLine("[Verdict & Recommendations]")
foreach($a in $advice){ [void]$sb.AppendLine("  * $a") }

$reportText = $sb.ToString()
$summaryPath = Join-Path $Journaux 'session-summary.txt'
[IO.File]::WriteAllText($summaryPath, $reportText, (New-Object Text.UTF8Encoding $false))

if($Markdown -or $Copy){
 $md = "### archstoneForAmd Telemetry Summary`r`n``````text`r`n$reportText``````"
 if($Copy){
  try{ Set-Clipboard -Value $md; Write-Host "Copied GitHub issue markdown block to clipboard." }catch{}
 }
 if($Markdown){ Write-Output $md } else { Write-Output $reportText }
} else {
 Write-Output $reportText
}
Write-Host "Saved report to: $summaryPath"
