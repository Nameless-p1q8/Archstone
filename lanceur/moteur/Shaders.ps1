# Shaders.ps1 - precompiles game graphics shaders locally from the player's own decrypted copy,
# with live progress display, RAM-aware concurrency, automatic shard retry/bisect isolation,
# and AMD Shader Health Check & Auto-Fixer.
#   -Tout       all worlds (otherwise essential shaders). Automatically resumes completed shards.
#   -CheckOnly  run pre-flight Shader Health Check & write donnees\journaux\shader-health.txt without compiling.
#   -AutoFix    clean proven-stale/mismatched/corrupt static caches (never touches saves or PlayedPipelines).
param(
 [string]$Racine='',
 [string]$Etat='',
 [switch]$Tout,
 [string]$Lang='en-US',
 [switch]$CheckOnly,
 [switch]$AutoFix
)
$ErrorActionPreference='Stop'
if(!$Racine){ $Racine=Split-Path -Parent $PSScriptRoot }
$Moteur=$PSScriptRoot
$Jeu=Join-Path $Racine 'jeu'
$Don=Join-Path $Racine 'donnees'
$Journaux=Join-Path $Don 'journaux'
$Outil="$Moteur\shaders"
$Trav="$Don\shaders-travail"
$Cible="$Don\shaders\static"
$HealthPath=Join-Path $Journaux 'shader-health.txt'
[void](New-Item -ItemType Directory -Force $Journaux)

$script:Tr=$null
if(Test-Path -LiteralPath "$Moteur\lang-erreurs.json"){
 $all=[IO.File]::ReadAllText("$Moteur\lang-erreurs.json",[Text.Encoding]::UTF8) | ConvertFrom-Json
 $k=$Lang; if(!$all.PSObject.Properties[$k]){ $k=($Lang -split '-')[0] }; if(!$all.PSObject.Properties[$k]){ $k='en' }
 $script:Tr=$all.$k
}
function L([string]$cle,[object[]]$a=@()){
 $s=if($script:Tr -and $script:Tr.PSObject.Properties[$cle]){ $script:Tr.$cle }else{ $cle }
 if($a.Count){ [string]::Format($s,$a) }else{ $s }
}
function Dire([string]$texte,[double]$part,[bool]$fini=$false,[bool]$ok=$true,[string]$consoleLine=''){
 $pClamped=[math]::Max(0.0,[math]::Min(1.0,$part))
 $msg=[ordered]@{etape='shaders';lotEnEchec=[bool]$script:lotEnEchec;texte=$texte;part=[math]::Round($pClamped,4);fini=$fini;ok=$ok;erreur=$(if($ok){''}else{$texte})} | ConvertTo-Json -Compress
 if($Etat){
  for($essaiN=0;$essaiN -lt 5;$essaiN++){
   try{ [IO.File]::WriteAllText($Etat,$msg,(New-Object Text.UTF8Encoding $false)); break }catch{ Start-Sleep -Milliseconds 30 }
  }
 }
 if($consoleLine){ $consoleLine }else{ "$(Get-Date -f HH:mm:ss) $([int](100*$pClamped)) % $texte" }
}
function Get-FreeRamGB {
 try{ return [math]::Round(((Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).FreePhysicalMemory / 1MB), 2) }catch{ return 8.0 }
}
function Get-TotalRamGB {
 try{ return [math]::Round(((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB), 1) }catch{ return 16.0 }
}
function Get-GpuSignature {
 $gpus=@()
 try{
  $gpus=@(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.Name -notmatch 'Basic Display|Indirect' } | ForEach-Object {
   [pscustomobject]@{ Name=$_.Name; Driver=$_.DriverVersion; IsAmd=($_.Name -match 'AMD|Radeon'); IsNvidia=($_.Name -match 'NVIDIA') }
  })
 }catch{}
 if(!$gpus.Count){ $gpus=@([pscustomobject]@{ Name='Unknown GPU'; Driver='unknown'; IsAmd=$false; IsNvidia=$false }) }
 $sig=($gpus | Sort-Object Name | ForEach-Object { "$($_.Name) [$($_.Driver)]" }) -join '; '
 [pscustomobject]@{
  Gpus=$gpus
  Signature=$sig
  HasAmd=(@($gpus | Where-Object { $_.IsAmd }).Count -gt 0)
  HasNvidia=(@($gpus | Where-Object { $_.IsNvidia }).Count -gt 0)
 }
}
function Format-Bar([double]$frac,[int]$width=20){
 $f=[math]::Max(0.0,[math]::Min(1.0,$frac))
 $fill=[int][math]::Floor($f * $width)
 '[' + ('#' * $fill) + ('-' * ($width - $fill)) + ']'
}
function Format-Duration([double]$sec){
 if($sec -lt 0){ $sec=0 }
 $ts=[TimeSpan]::FromSeconds([int]$sec)
 if($ts.TotalHours -ge 1){ return ('{0:D2}:{1:D2}:{2:D2}' -f [int]$ts.TotalHours,$ts.Minutes,$ts.Seconds) }
 return ('{0:D2}:{1:D2}' -f $ts.Minutes,$ts.Seconds)
}
function Lancer([string]$prog,[string[]]$arguments,[string]$sortie){
 $pr=Start-Process $prog -ArgumentList $arguments -WorkingDirectory $Trav -WindowStyle Hidden -PassThru -RedirectStandardOutput "$sortie.out" -RedirectStandardError "$sortie.err"
 $null=$pr.Handle
 try{ $pr.PriorityClass='Normal' }catch{}
 $pr
}

function Invoke-ShaderHealthCheck {
 param(
  [string]$GameId,
  [string]$GameVer,
  [string]$EngineHash,
  [object]$GpuInfo,
  [bool]$DoAutoFix
 )
 $issues = New-Object Collections.Generic.List[string]
 $fixes  = New-Object Collections.Generic.List[string]
 $notes  = New-Object Collections.Generic.List[string]
 $needsRebuild = $false

 $binPath  = Join-Path $Cible "$GameId.binaries"
 $featPath = Join-Path $Cible "$GameId.features"
 $metaPath = Join-Path $Cible 'shader-driver.json'
 $hasBin   = Test-Path -LiteralPath $binPath -PathType Leaf
 $hasFeat  = Test-Path -LiteralPath $featPath -PathType Leaf
 $binBytes = if($hasBin){ (Get-Item -LiteralPath $binPath).Length }else{ 0L }
 $featBytes= if($hasFeat){ (Get-Item -LiteralPath $featPath).Length }else{ 0L }

 # 1. Static cache presence & pairing check
 if(!$hasBin -and !$hasFeat){
  $issues.Add("No precompiled static shader store found for $GameId.")
  $needsRebuild = $true
 } elseif($hasBin -xor $hasFeat -or $binBytes -lt 1MB -or $featBytes -eq 0){
  $issues.Add("Static shader store for $GameId is incomplete or corrupt (binaries=$([math]::Round($binBytes/1MB,2)) MiB, features=$featBytes B).")
  $needsRebuild = $true
  if($DoAutoFix){
   foreach($p in @($binPath,$featPath,"$Cible\$GameId.prefetch","$Cible\$GameId.prefetch.idx",$metaPath)){
    if(Test-Path -LiteralPath $p -PathType Leaf){
     Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
     $fixes.Add("Removed corrupt/orphaned static cache file: $(Split-Path -Leaf $p)")
    }
   }
  }
 } else {
  $notes.Add("Static shader store present: $(Split-Path -Leaf $binPath) ($([math]::Round($binBytes/1MB,1)) MiB) + .features ($featBytes B).")
 }

 # 2. Driver / engine signature check against shader-driver.json
 if(Test-Path -LiteralPath $metaPath -PathType Leaf){
  try{
   $meta=[IO.File]::ReadAllText($metaPath,[Text.Encoding]::UTF8) | ConvertFrom-Json
   $driverChanged = ($meta.gpuSignature -and $meta.gpuSignature -ne $GpuInfo.Signature)
   $engineChanged = ($meta.engineHash -and $meta.engineHash -ne $EngineHash)
   if($driverChanged){
    $issues.Add("GPU driver changed since static shaders were compiled (was: '$($meta.gpuSignature)', now: '$($GpuInfo.Signature)'). Stale binaries will miss at runtime.")
    $needsRebuild = $true
    if($DoAutoFix){
     foreach($p in @($binPath,$featPath,"$Cible\$GameId.prefetch","$Cible\$GameId.prefetch.idx",$metaPath)){
      if(Test-Path -LiteralPath $p -PathType Leaf){
       Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
       $fixes.Add("Cleaned stale static file after driver update: $(Split-Path -Leaf $p)")
      }
     }
    }
   } elseif($engineChanged){
    $notes.Add("Engine PRX was updated since static shaders were built; static store binaries remain driver-keyed and reusable, prefetch index will refresh automatically.")
   } else {
    $notes.Add("GPU driver and engine signature match shader-driver.json ($($GpuInfo.Signature)).")
   }
  }catch{
   $notes.Add("Could not parse shader-driver.json; will refresh metadata on next build.")
  }
 } elseif($hasBin -and $hasFeat){
  $notes.Add("Legacy static shader store (no shader-driver.json yet) - preserved intact; stamp will be recorded on next build.")
 }

 # 3. Check latest gameplay log for AMD driver key-mismatch / 0% static store hits
 $latestLog = Get-ChildItem -LiteralPath $Journaux -Filter 'jeu-*.out' -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -gt 20KB } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
 if($latestLog){
  $logTxt = [IO.File]::ReadAllText($latestLog.FullName)
  if($logTxt -match 'Static pipeline store:.*incompatible|Static store:.*driver mismatch|static store refused'){
   $issues.Add("Latest session ($($latestLog.Name)) reported an incompatible/refused static pipeline store.")
   $needsRebuild = $true
   if($DoAutoFix){
    foreach($p in @($binPath,$featPath,"$Cible\$GameId.prefetch","$Cible\$GameId.prefetch.idx",$metaPath)){
     if(Test-Path -LiteralPath $p -PathType Leaf){
      Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
      $fixes.Add("Cleaned mismatched static cache flagged by $($latestLog.Name): $(Split-Path -Leaf $p)")
     }
    }
   }
  } elseif($logTxt -match 'Played pipelines:\s*(\d+)\s*loaded'){
   $notes.Add("Latest session ($($latestLog.Name)) loaded $($Matches[1]) PlayedPipelines cleanly.")
  }
 }

 # 4. Pre-check .reserve.bin (KYTY_SHADER_RESERVE AMD shader VRAM filler cache)
 $localRoot = Join-Path $Don 'shaders\local'
 $reserveFiles = @()
 $playedFiles  = @()
 if(Test-Path -LiteralPath $localRoot -PathType Container){
  $reserveFiles = @(Get-ChildItem -LiteralPath $localRoot -Recurse -Filter '*.reserve.bin' -File -ErrorAction SilentlyContinue)
  $playedFiles  = @(Get-ChildItem -LiteralPath $localRoot -Recurse -Filter '*.played*.binaries' -File -ErrorAction SilentlyContinue)
 }
 if($reserveFiles.Count -gt 0){
  $rSum = ($reserveFiles | Measure-Object Length -Sum).Sum
  $notes.Add("KYTY_SHADER_RESERVE cache (.reserve.bin) ready: $($reserveFiles.Count) file(s), $([math]::Round($rSum/1KB,1)) KiB (fast ~50 ms startup).")
 } else {
  $notes.Add("KYTY_SHADER_RESERVE cache (.reserve.bin) not created yet - will auto-generate in ~1 s on first game launch.")
 }
 if($playedFiles.Count -gt 0){
  $pSum = ($playedFiles | Measure-Object Length -Sum).Sum
  $notes.Add("PlayedPipelines preserved (untouched): $($playedFiles.Count) file(s), $([math]::Round($pSum/1MB,1)) MiB.")
 } else {
  $notes.Add("PlayedPipelines: none saved yet (accumulates automatically as you play).")
 }

 # 5. Clean stale temporary NVIDIA/work cache folders (never touches saves or PlayedPipelines)
 $nvTmp = Join-Path $Don 'shaders\nv'
 if($DoAutoFix -and !$GpuInfo.HasNvidia -and (Test-Path -LiteralPath $nvTmp -PathType Container)){
  $nvItems = @(Get-ChildItem -LiteralPath $nvTmp -Force -ErrorAction SilentlyContinue)
  if($nvItems.Count -gt 0){
   Remove-Item -LiteralPath $nvTmp -Recurse -Force -ErrorAction SilentlyContinue
   $fixes.Add("Cleaned unused NVIDIA shader temp folder (donnees\shaders\nv).")
  }
 }

 # 6. RAM & Disk pre-check
 $freeRam = Get-FreeRamGB
 $totRam  = Get-TotalRamGB
 $drive   = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Racine)))
 $freeGB  = [math]::Round($drive.AvailableFreeSpace / 1GB, 1)
 if($freeRam -lt 4.0){
  $issues.Add("Low free RAM ($freeRam GB free of $totRam GB). Close heavy apps to speed up shader prep and avoid Windows paging.")
 } else {
  $notes.Add("System memory healthy: $freeRam GB free of $totRam GB.")
 }
 if($freeGB -lt 6.0){
  $issues.Add("Low free disk space on $($drive.Name) ($freeGB GB free; 6 GB recommended for shader work).")
 } else {
  $notes.Add("Disk space on $($drive.Name): $freeGB GB free.")
 }

 [pscustomobject]@{
  NeedsRebuild=$needsRebuild
  Issues=$issues
  Fixes=$fixes
  Notes=$notes
  FreeRamGB=$freeRam
  TotalRamGB=$totRam
  FreeDiskGB=$freeGB
  BinBytes=$binBytes
  PlayedCount=$playedFiles.Count
  ReserveReady=($reserveFiles.Count -gt 0)
 }
}

function Write-ShaderHealthReport {
 param(
  [string]$Mode,
  [string]$GameId,
  [string]$GameVer,
  [object]$GpuInfo,
  [object]$Health,
  [object[]]$SlowShards=@(),
  [object[]]$FailedShards=@(),
  [int]$RetriedCount=0,
  [int]$SplitCount=0,
  [int]$DoneCount=0,
  [int]$TotalCount=0,
  [double]$ElapsedSec=0,
  [string[]]$BlockedLines=@(),
  [string]$Status='OK'
 )
 $sb = New-Object Text.StringBuilder
 [void]$sb.AppendLine("======================================================================")
 [void]$sb.AppendLine("  archstoneForAmd - Shader Health & Precompilation Report")
 [void]$sb.AppendLine("======================================================================")
 [void]$sb.AppendLine("Generated  : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
 [void]$sb.AppendLine("Mode       : $Mode")
 [void]$sb.AppendLine("Status     : $Status")
 [void]$sb.AppendLine("Game       : $GameId (version $GameVer)")
 [void]$sb.AppendLine("GPU/Driver : $($GpuInfo.Signature)")
 [void]$sb.AppendLine("Memory     : $($Health.FreeRamGB) GB free / $($Health.TotalRamGB) GB total | Disk free: $($Health.FreeDiskGB) GB")
 [void]$sb.AppendLine("")
 [void]$sb.AppendLine("[Health Checks]")
 foreach($n in $Health.Notes){ [void]$sb.AppendLine("  [OK]   $n") }
 foreach($i in $Health.Issues){ [void]$sb.AppendLine("  [WARN] $i") }
 if($Health.Fixes.Count -gt 0){
  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("[Auto-Fixer Actions (Saves & PlayedPipelines NEVER touched)]")
  foreach($f in $Health.Fixes){ [void]$sb.AppendLine("  [FIX]  $f") }
 }
 if($TotalCount -gt 0){
  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("[Compilation Summary]")
  [void]$sb.AppendLine("  Shards completed : $DoneCount / $TotalCount in $(Format-Duration $ElapsedSec)")
  [void]$sb.AppendLine("  Auto-retried     : $RetriedCount")
  [void]$sb.AppendLine("  Bisect-isolated  : $SplitCount")
  [void]$sb.AppendLine("  Failed shards    : $($FailedShards.Count)")
  if($FailedShards.Count -gt 0){
   [void]$sb.AppendLine("")
   [void]$sb.AppendLine("[Failed Shards]")
   foreach($fs in $FailedShards){
    [void]$sb.AppendLine("  - $($fs.Tag) (exit=$($fs.Code), $([math]::Round($fs.Sec,1)) s): $($fs.Reason)")
   }
  }
  if($SlowShards.Count -gt 0){
   [void]$sb.AppendLine("")
   [void]$sb.AppendLine("[Slow Shards (> 60 s)]")
   foreach($ss in ($SlowShards | Sort-Object Sec -Descending | Select-Object -First 20)){
    [void]$sb.AppendLine("  - $($ss.Tag): $([math]::Round($ss.Sec,1)) s")
   }
  }
  if($BlockedLines.Count -gt 0){
   [void]$sb.AppendLine("")
   [void]$sb.AppendLine("[Refused / Stuck Shaders]")
   foreach($bl in ($BlockedLines | Select-Object -Unique | Select-Object -First 40)){
    [void]$sb.AppendLine("  - $bl")
   }
  }
 }
 [void]$sb.AppendLine("")
 [void]$sb.AppendLine("Note: Your saves (donnees\sauvegardes*) and PlayedPipelines (*.played*.binaries)")
 [void]$sb.AppendLine("are always preserved by the Shader Health Check & Auto-Fixer.")
 [IO.File]::WriteAllText($HealthPath,$sb.ToString(),(New-Object Text.UTF8Encoding $false))
}

try{
 $emp=if($Tout){'complet.hints'}else{'essentiel.hints'}
 foreach($outilRequis in 'archshaders.exe','archcharge.exe','libSceAgcDriver.prx','ordinaux.txt','pass-states.json',$emp){
  if(!(Test-Path -LiteralPath "$Outil\$outilRequis" -PathType Leaf)){ throw (L 'incomplete_file' @($outilRequis)) }
 }
 $fab=[IO.File]::ReadAllText("$Jeu\fabrique.json") | ConvertFrom-Json
 $pj=[IO.File]::ReadAllText("$($fab.app0)\sce_sys\param.json")
 $tid=[regex]::Match($pj,'"titleId"\s*:\s*"([^"]+)"').Groups[1].Value; if(!$tid){$tid='PPSA01341'}
 $ver=[regex]::Match($pj,'"contentVersion"\s*:\s*"([^"]+)"').Groups[1].Value; if(!$ver){$ver='01.007.000'}
 $id="${tid}_${ver}"
 $versionOutil=(Get-FileHash -LiteralPath "$Outil\libSceAgcDriver.prx").Hash
 $gpuInfo=Get-GpuSignature

 # Pre-flight Shader Health Check & Auto-Fixer
 $runAutoFix = [bool]($AutoFix -or !$CheckOnly)
 $health = Invoke-ShaderHealthCheck -GameId $id -GameVer $ver -EngineHash $versionOutil -GpuInfo $gpuInfo -DoAutoFix $runAutoFix
 if($CheckOnly){
  $st = if($health.NeedsRebuild){ 'NEEDS_REBUILD' }elseif($health.Issues.Count -gt 0){ 'WARNINGS' }else{ 'HEALTHY' }
  Write-ShaderHealthReport -Mode 'CheckOnly' -GameId $id -GameVer $ver -GpuInfo $gpuInfo -Health $health -Status $st
  Get-Content -LiteralPath $HealthPath
  if($health.NeedsRebuild){ exit 2 }
  exit 0
 }

 $travPrefix=([IO.Path]::GetFullPath($Trav).TrimEnd('\')+'\')
 $jeuxEnCours=@(Get-Process DSRemake -ErrorAction SilentlyContinue | Where-Object {
  if($_.HasExited){ return $false }
  $p=$null; try{ $p=$_.Path }catch{}
  if($p -and $p.StartsWith($travPrefix,[StringComparison]::OrdinalIgnoreCase)){ return $false }
  return $true
 })
 if($jeuxEnCours.Count){ throw (L 'game_running') }
 Dire (L 'sh_read') 0 | Out-Null
 $versionSelection=if($ver -eq '01.007.000'){(Get-FileHash -LiteralPath "$Outil\$emp").Hash}else{"seeds-$ver"}
 # Run the precompiler under the game executable's filename (DSRemake.exe): AMD's Windows Vulkan driver
 # (amdvlk64.dll) hashes the process .exe name into vkGetPipelineKeyKHR / binary keys while keeping the
 # global device signature identical, so running as archcharge.exe yields 0% static cache hits in DSRemake.exe.
 $repriseCle="verified-3-dsremake|$($gpuInfo.Signature)|$versionOutil|$versionSelection|$id|$(if($Tout){'tout'}else{'essentiel'})|$($fab.exe)"
 $reprise=$false
 if(Test-Path -LiteralPath $Trav){
  $ancien=Join-Path $Trav 'j'
  if(Test-Path -LiteralPath $ancien){
   $diag=Join-Path $Journaux ("shaders-"+[guid]::NewGuid().ToString('N'))
   [void](New-Item -ItemType Directory -Path $diag)
   Get-ChildItem -LiteralPath $ancien -File | Where-Object {$_.Extension -in '.err','.out'} | Copy-Item -Destination $diag
  }
  $cleF=Join-Path $Trav 'reprise.txt'
  if((Test-Path -LiteralPath $cleF -PathType Leaf) -and ([IO.File]::ReadAllText($cleF).Trim() -eq $repriseCle) -and (Test-Path -LiteralPath "$Trav\choix.seeds" -PathType Leaf) -and (Test-Path -LiteralPath "$Trav\_PipelineCache\static")){
   $reprise=$true
  } else {
   Remove-Item -LiteralPath $Trav -Recurse -Force
  }
 }
 if(!$reprise){ $dr=New-Object IO.DriveInfo ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Racine))); if($dr.AvailableFreeSpace -lt 6GB){ throw (L 'no_space' @($dr.Name,("{0:N1}" -f ($dr.AvailableFreeSpace/1GB)),'6')) } }   # [place-0114]
 [void](New-Item -ItemType Directory -Force "$Trav\libs","$Trav\j","$Trav\nv","$Trav\data","$Trav\app0\sce_sys","$Trav\_PipelineCache\claims","$Trav\_PipelineCache\static")
 [IO.File]::WriteAllText("$Trav\reprise.txt",$repriseCle,(New-Object Text.UTF8Encoding $false))
 Get-ChildItem -LiteralPath "$Moteur\libs" -Filter *.prx -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination "$Trav\libs" -Force }
 Copy-Item -LiteralPath "$Outil\libSceAgcDriver.prx" -Destination "$Trav\libs" -Force
 Get-ChildItem -LiteralPath "$Moteur\dll" -Filter *.dll -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $Trav -Force }
 Get-ChildItem -LiteralPath "$Outil" -Filter *.dll -File | Where-Object { !(Test-Path -LiteralPath (Join-Path $Trav $_.Name)) } | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $Trav }
 $prepExe="$Trav\DSRemake.exe"
 Copy-Item -LiteralPath "$Outil\archcharge.exe" -Destination $prepExe -Force
 Copy-Item -LiteralPath "$($fab.app0)\sce_sys\param.json" "$Trav\app0\sce_sys" -Force

 # 1) Seed generation (01.007.000 applies hints; 01.005.000 uses direct seeds)
 if(!$reprise){
  if($ver -eq '01.007.000'){
   $q1=Lancer "$Outil\archshaders.exe" @('--game',"`"$($fab.app0)`"",'--make-seeds',"`"$Trav\tout.seeds`"",'--states',"`"$Outil\pass-states.json`"") "$Trav\j\liste"
   $w=[Diagnostics.Stopwatch]::StartNew()
   while(!$q1.WaitForExit(500)){ Dire (L 'sh_read') ([math]::Min(.04,$w.Elapsed.TotalSeconds/2000)) | Out-Null }
   if($q1.ExitCode){ throw (L 'sh_list_fail' @($q1.ExitCode)) }
   $q2=Lancer "$Outil\archshaders.exe" @('--game',"`"$($fab.app0)`"",'--seeds',"`"$Trav\tout.seeds`"",'--apply-hints',"`"$Outil\$emp`"",'--out',"`"$Trav\choix.seeds`"") "$Trav\j\choix"
   $q2.WaitForExit(); if($q2.ExitCode){ throw (L 'sh_sel_fail' @($q2.ExitCode)) }
  } else {
   $stagesArg=if($Tout){'cs,gfx'}else{'cs'}
   $q1=Lancer "$Outil\archshaders.exe" @('--game',"`"$($fab.app0)`"",'--make-seeds',"`"$Trav\choix.seeds`"",'--states',"`"$Outil\pass-states.json`"",'--stages',$stagesArg) "$Trav\j\liste"
   $w=[Diagnostics.Stopwatch]::StartNew()
   while(!$q1.WaitForExit(500)){ Dire (L 'sh_read') ([math]::Min(.04,$w.Elapsed.TotalSeconds/2000)) | Out-Null }
   if($q1.ExitCode){ throw (L 'sh_list_fail' @($q1.ExitCode)) }
  }
 }
 # Apply the same engine env vars as the game so pipeline keys match
 if(Test-Path -LiteralPath "$Journaux\preparation.txt" -PathType Leaf){
  foreach($ligne in [IO.File]::ReadAllLines("$Journaux\preparation.txt")){
   $cle,$val=$ligne.TrimStart([char]0xfeff) -split '=',2
   if($cle -match '^(KYTY|APS5|ARCHSTONE|ANYPS5)_' -and $cle -notmatch 'DLSS|UPSCALER|HITCH|WARMUP|LOG|ESSAI|GEL'){
    [Environment]::SetEnvironmentVariable($cle,$val,'Process')
   }
  }
 }
 $env:KYTY_PRECOMPILE_CLAIMS="$Trav\_PipelineCache\claims"
 $env:KYTY_PRECOMPILE_STUCK="$Trav\bloques.txt"
 $env:KYTY_PRECOMPILE_SHARD_CAP=$(if($gpuInfo.HasNvidia){'210'}else{'0'})
 $env:ARCHSTONE_GEL='0'

 $ord=([IO.File]::ReadAllText("$Outil\ordinaux.txt")).Trim().Split(' ')
 $coeurs=[Environment]::ProcessorCount
 $fils=2
 $ramFree=Get-FreeRamGB
 $maxCpu=[math]::Max(1,[int][math]::Floor($coeurs/2))
 $maxRam=[math]::Max(1,[int][math]::Floor($ramFree/2.0))
 $fois=[math]::Min($maxCpu,$maxRam)
 if($fois -gt 10){ $fois=10 }
 Write-Output "$(Get-Date -f HH:mm:ss) [Shader Health] GPU: $($gpuInfo.Signature) | Free RAM: $ramFree GB | Workers: $fois (2 threads/shard)"

 function Fabrique([string]$demande,[string]$nom){
  $env:ARCHSTONE_PREPARE=$demande
  $env:__GL_SHADER_DISK_CACHE_PATH="$Trav\nv\$nom"
  [void](New-Item -ItemType Directory -Force "$Trav\nv\$nom")
  Lancer $prepExe (@('libs')+$ord+@('0','0','600000')) "$Trav\j\$nom"
 }

 # Dry-run plan deduplicates identical pipelines across shards (saves ~34% of compiles).
 $planF="$Trav\plan.bin"
 if(!(Test-Path -LiteralPath $planF -PathType Leaf)){
  $planThreads=[math]::Max(2,[math]::Min(14,$coeurs - 2))
  $qp=Fabrique "$Trav\choix.seeds|0|1|$planThreads|$planF|1" 'plan'
  while(!$qp.WaitForExit(500)){ Dire (L 'sh_read') 0.045 | Out-Null }
  if($qp.ExitCode -or !(Test-Path -LiteralPath $planF -PathType Leaf)){ Remove-Item -LiteralPath $planF -Force -ErrorAction SilentlyContinue; $planF='' }
 }

 $doneDir="$Trav\_PipelineCache\done"; [void](New-Item -ItemType Directory -Force $doneDir)
 $n=if($Tout){if($ver -eq '01.007.000'){144}else{96}}else{36}
 $total=$n; $faits=0; $termines=0; $mauvais=0; $retriedCount=0; $splitCount=0; $premierEchec=$null
 $slowShards   = New-Object Collections.Generic.List[object]
 $failedShards = New-Object Collections.Generic.List[object]
 $blockedLines = New-Object Collections.Generic.List[string]
 $file=New-Object Collections.Queue
 for($i=0;$i -lt $n;$i++){ $file.Enqueue(@($i,$n,0,$fils)) }
 $actifs=@()
 $w=[Diagnostics.Stopwatch]::StartNew()
 $lastTick=0.0
 $lastRamPoll=0.0
 $curRam=$ramFree

 while($file.Count -or $actifs.Count){
  # Dynamic RAM-aware throttling every 3 seconds
  if(($w.Elapsed.TotalSeconds - $lastRamPoll) -ge 3.0){
   $curRam=Get-FreeRamGB
   $lastRamPoll=$w.Elapsed.TotalSeconds
  }
  $allowedWorkers = if($curRam -lt 2.5){ 1 }elseif($curRam -lt 4.5){ [math]::Min($fois,2) }else{ [math]::Min($fois,[math]::Max(1,[int][math]::Floor($curRam/2.0))) }
  while($file.Count -and $actifs.Count -lt $allowedWorkers){
   $m=$file.Dequeue()
   $tag="m$($m[0])-$($m[1])"
   $marqueDone=Join-Path $doneDir "$tag.ok"
   $marqueSplit=Join-Path $doneDir "$tag.split"
   if($reprise -and (Test-Path -LiteralPath $marqueDone -PathType Leaf)){ $faits++; $termines++; continue }
   if($reprise -and (Test-Path -LiteralPath $marqueSplit -PathType Leaf) -and $m[1] -lt 6000){
    $faits++; $total+=2; $file.Enqueue(@($m[0],(2*$m[1]),0,$fils)); $file.Enqueue(@(($m[0]+$m[1]),(2*$m[1]),0,$fils)); continue
   }
   $essais=if($m.Count -ge 3){$m[2]}else{0}
   $wThreads=if($m.Count -ge 4){$m[3]}else{$fils}
   $runTag=if($essais -gt 0){ "${tag}_r$essais" }else{ $tag }
   $actifs+=[pscustomobject]@{
    p=(Fabrique "$Trav\choix.seeds|$($m[0])|$($m[1])|$wThreads|$planF|0" $runTag)
    journal=$runTag; baseTag=$tag; i=$m[0]; n=$m[1]; essais=$essais; started=$w.Elapsed.TotalSeconds
   }
  }
  if(!$actifs.Count){ continue }
  Start-Sleep -Milliseconds 120
  $finis=@($actifs | Where-Object {$_.p.HasExited})
  foreach($a1 in $finis){
   $faits++
   $a1.p.WaitForExit()
   $dur=$w.Elapsed.TotalSeconds - $a1.started
   if($dur -gt 60.0){ $slowShards.Add([pscustomobject]@{ Tag=$a1.journal; Sec=$dur }) }
   $code=$a1.p.ExitCode
   $sortie="$Trav\j\$($a1.journal).out"
   $trace=if(Test-Path -LiteralPath $sortie -PathType Leaf){[IO.File]::ReadAllText($sortie)}else{''}
   $reason=''
   if($trace -match 'Pipeline refused by the driver:|pipelines left out: the driver never finished'){
    $code=1
    $reason=$Matches[0]
    $blockedLines.Add("$($a1.journal): $reason")
    [IO.File]::AppendAllText("$Trav\j\$($a1.journal).err",[Environment]::NewLine+$reason)
   }
   if($code -eq 0 -and $trace -notmatch '\[preparation\] fini, laisses 0\b'){
    $code=1
    $reason='missing completion record'
    [IO.File]::AppendAllText("$Trav\j\$($a1.journal).err",[Environment]::NewLine+"$($a1.journal): $reason")
   }
   if($code -eq 3 -and $a1.n -lt 6000){
    [IO.File]::WriteAllText((Join-Path $doneDir "$($a1.baseTag).split"),'1')
    $splitCount++; $total+=2
    $file.Enqueue(@($a1.i,(2*$a1.n),0,$fils)); $file.Enqueue(@(($a1.i+$a1.n),(2*$a1.n),0,$fils))
   } elseif($code -eq 4 -and $a1.essais -lt 3){
    $retriedCount++; $total++
    $file.Enqueue(@($a1.i,$a1.n,($a1.essais+1),1))
   } elseif($code -ne 0 -and $a1.essais -eq 0){
    # Auto-retry once single-threaded before isolating via bisect split
    $retriedCount++; $total++
    $file.Enqueue(@($a1.i,$a1.n,1,1))
   } elseif($code -ne 0 -and $a1.n -lt 6000){
    # Bisect failing shard to isolate any problematic shader while saving the rest
    [IO.File]::WriteAllText((Join-Path $doneDir "$($a1.baseTag).split"),'1')
    $splitCount++; $total+=2
    $file.Enqueue(@($a1.i,(2*$a1.n),0,1)); $file.Enqueue(@(($a1.i+$a1.n),(2*$a1.n),0,1))
   } else {
    $termines++
    if($code -eq 0){
     [IO.File]::WriteAllText((Join-Path $doneDir "$($a1.baseTag).ok"),'1')
    } else {
     $mauvais++
     if(!$premierEchec){ $premierEchec=$a1.journal }
     if(!$reason){
      $errF="$Trav\j\$($a1.journal).err"
      if(Test-Path -LiteralPath $errF -PathType Leaf){ $reason=((Get-Content -LiteralPath $errF -Tail 2 -ErrorAction SilentlyContinue) -join ' / ') }
      if(!$reason){ $reason="exit code $code" }
     }
     $failedShards.Add([pscustomobject]@{ Tag=$a1.journal; Code=$code; Sec=$dur; Reason=$reason })
    }
   }
   if($mauvais -gt 8 -and $mauvais -gt $termines/2){ $file.Clear() }
   $frac=0.05 + 0.93 * ($faits / [math]::Max(1,$total))
   $reste=if($faits -gt 5){ [int][math]::Ceiling($w.Elapsed.TotalMinutes/$faits*($total-$faits)) }else{0}
   $etaTxt=if($reste){" (~$reste min left)"}else{''}
   $bar=Format-Bar $frac 20
   $line="$(Get-Date -f HH:mm:ss) $bar $([int](100*$frac))% | $faits/$total shards | active=$($actifs.Count - $finis.Count)/$allowedWorkers | fail=$mauvais retry=$retriedCount split=$splitCount | RAM=${curRam}GB | $(Format-Duration $w.Elapsed.TotalSeconds)$etaTxt"
   Dire (L 'sh_prep' @("$(if($reste){" ($reste min)"})")) $frac $false $true $line
   $lastTick=$w.Elapsed.TotalSeconds
  }
  $actifs=@($actifs | Where-Object {$_ -notin $finis})
  # Heartbeat progress line every 10 s when long shards are running
  if($actifs.Count -and ($w.Elapsed.TotalSeconds - $lastTick) -ge 10.0){
   $frac=0.05 + 0.93 * ($faits / [math]::Max(1,$total))
   $bar=Format-Bar $frac 20
   $line="$(Get-Date -f HH:mm:ss) $bar $([int](100*$frac))% | $faits/$total shards | active=$($actifs.Count)/$allowedWorkers | fail=$mauvais | RAM=${curRam}GB | $(Format-Duration $w.Elapsed.TotalSeconds)"
   Dire (L 'sh_prep' @('')) $frac $false $true $line
   $lastTick=$w.Elapsed.TotalSeconds
  }
 }

 if(Test-Path -LiteralPath "$Trav\bloques.txt" -PathType Leaf){
  foreach($bl in (Get-Content -LiteralPath "$Trav\bloques.txt" -ErrorAction SilentlyContinue)){
   if($bl.Trim()){ $blockedLines.Add($bl.Trim()) }
  }
 }

 $marqueRate="$Trav\deja-reessaye.txt"
 if($mauvais -gt 0 -and ($mauvais -gt $termines/2 -or !(Test-Path -LiteralPath $marqueRate -PathType Leaf))){
  [IO.File]::WriteAllText($marqueRate,"$mauvais")
  $det=''; $ef=Get-ChildItem -LiteralPath "$Trav\j" -Filter "$premierEchec.err" -File -ErrorAction SilentlyContinue | Where-Object {$_.Length -gt 0} | Select-Object -First 1
  if($ef){ $det=' | '+((Get-Content -LiteralPath $ef.FullName -Tail 3 -ErrorAction SilentlyContinue) -join ' / ') }
  Write-ShaderHealthReport -Mode $(if($Tout){'AllWorlds'}else{'Essential'}) -GameId $id -GameVer $ver -GpuInfo $gpuInfo -Health $health -SlowShards $slowShards.ToArray() -FailedShards $failedShards.ToArray() -RetriedCount $retriedCount -SplitCount $splitCount -DoneCount $termines -TotalCount $total -ElapsedSec $w.Elapsed.TotalSeconds -BlockedLines $blockedLines.ToArray() -Status 'PARTIAL_FAILURE'
  $script:lotEnEchec=$true
  throw ((L 'sh_batch_fail' @($mauvais,$termines))+$det)
 }

 $fu=Fabrique 'merge' 'reunion'; $fu.WaitForExit()
 $mag="$Trav\_PipelineCache\static\$id.binaries"
 if($fu.ExitCode -or !(Test-Path -LiteralPath $mag -PathType Leaf) -or !(Test-Path -LiteralPath "$Trav\_PipelineCache\static\$id.features" -PathType Leaf) -or (Get-Item -LiteralPath $mag).Length -eq 0 -or (Get-Item -LiteralPath "$Trav\_PipelineCache\static\$id.features").Length -eq 0){
  throw (L 'sh_merge_fail' @($fu.ExitCode))
 }
 [void](New-Item -ItemType Directory -Force $Cible)
 foreach($e in 'binaries','features'){ Move-Item -LiteralPath "$Trav\_PipelineCache\static\$id.$e" "$Cible\$id.$e" -Force }
 $binSize=(Get-Item -LiteralPath "$Cible\$id.binaries").Length
 [IO.File]::WriteAllText("$Cible\fabrique.txt","$(if($Tout){'tout'}else{'essentiel'}) $(Get-Date -f s) $([int]$w.Elapsed.TotalSeconds) s, $faits lots, $mauvais echecs, $binSize octets")
 $preuve=[ordered]@{installationId=$fab.installationId;id=$id;tout=[bool]$Tout;lots=$termines;echecs=$mauvais;octets=$binSize}
 [IO.File]::WriteAllText("$Cible\installation-shaders.json",($preuve|ConvertTo-Json -Compress),(New-Object Text.UTF8Encoding $false))
 # Stamp GPU driver & engine hash for future pre-flight health checks
 $driverStamp=[ordered]@{gpuSignature=$gpuInfo.Signature;engineHash=$versionOutil;id=$id;tout=[bool]$Tout;created=(Get-Date -f s);octets=$binSize}
 [IO.File]::WriteAllText("$Cible\shader-driver.json",($driverStamp|ConvertTo-Json -Compress),(New-Object Text.UTF8Encoding $false))

 Copy-Item "$Trav\j\liste.out","$Trav\j\choix.out" $Journaux -Force -ErrorAction SilentlyContinue
 Remove-Item -LiteralPath $Trav -Recurse -Force -ErrorAction SilentlyContinue
 if($mauvais){ [IO.File]::AppendAllText("$Journaux\shaders-erreur.txt","$(Get-Date) cache partiel : $mauvais lots rates sur $termines, premier $premierEchec`r`n") }
 $postHealth = Invoke-ShaderHealthCheck -GameId $id -GameVer $ver -EngineHash $versionOutil -GpuInfo $gpuInfo -DoAutoFix $false
 Write-ShaderHealthReport -Mode $(if($Tout){'AllWorlds'}else{'Essential'}) -GameId $id -GameVer $ver -GpuInfo $gpuInfo -Health $postHealth -SlowShards $slowShards.ToArray() -FailedShards $failedShards.ToArray() -RetriedCount $retriedCount -SplitCount $splitCount -DoneCount $termines -TotalCount $total -ElapsedSec $w.Elapsed.TotalSeconds -BlockedLines $blockedLines.ToArray() -Status $(if($mauvais){'COMPLETED_WITH_SKIPS'}else{'HEALTHY'})
 Dire ((L 'sh_ready')+$(if($mauvais){" ($($termines-$mauvais)/$termines)"}else{''})) 1 $true
 exit 0
}catch{
 [IO.File]::AppendAllText("$Journaux\shaders-erreur.txt","$(Get-Date) $_ ligne $($_.InvocationInfo.ScriptLineNumber)`r`n")
 Dire "$($_.Exception.Message)" 0 $true $false
 exit 1
}
