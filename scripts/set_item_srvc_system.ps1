# set_item_srvc_system.ps1  (ASCII-only on purpose: avoids PowerShell 5.1 BOM/ANSI breakage)
# Flips Item_Catalog.itm_srvc ("service item" flag) for ONE item on MAMORA (localhost).
# Runs as NT AUTHORITY\SYSTEM (sysadmin) via a temporary task -- same proven pattern as
# grant_wallet_writer_system.ps1. localhost Integrated Security = SYSTEM = sysadmin, so no
# password and no grant needed.
#
# Usage (ON THE MASTER, PowerShell "Run as Administrator"):
#   Remove service flag (for the return):   .\set_item_srvc_system.ps1
#   Restore it after the return:            .\set_item_srvc_system.ps1 -Value 1
#
# Scoped: WHERE itm_id=<ItmId> AND itm_srvc=<opposite>  -- one row, one column, nothing else.
param(
  [long]$ItmId = 72109,
  [ValidateSet(0, 1)][int]$Value = 0   # 0 = remove service flag (return) ; 1 = restore it
)
$ErrorActionPreference = "Stop"
function L($m) { Write-Host ("{0}  {1}" -f (Get-Date -Format 'HH:mm:ss'), $m) }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { L "STOP: open PowerShell as Administrator first."; exit 1 }

$old = 1 - $Value
$tmp = Join-Path $env:TEMP ("phx_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$outFile = Join-Path $tmp "out.txt"
$runFile = Join-Path $tmp "run.ps1"

# Literal block (@'...'@): variables are NOT expanded here; values injected via placeholders only.
$psRun = @'
$out = '__OUTFILE__'
'=== start ' + (Get-Date -Format 'HH:mm:ss') + ' ===' | Set-Content -LiteralPath $out -Encoding UTF8
try {
  $cn = New-Object System.Data.SqlClient.SqlConnection('Server=localhost,1433;Database=Genius;Integrated Security=SSPI;Connect Timeout=20')
  $cn.Open()
  $w = $cn.CreateCommand(); $w.CommandText = "SELECT SUSER_SNAME()+' | '+@@SERVERNAME+' | '+DB_NAME()"
  ('connected as: ' + $w.ExecuteScalar()) | Add-Content -LiteralPath $out -Encoding UTF8
  $b = $cn.CreateCommand(); $b.CommandText = "SELECT itm_srvc FROM Item_Catalog WHERE itm_id=__ITMID__"
  ('BEFORE itm_srvc = ' + $b.ExecuteScalar()) | Add-Content -LiteralPath $out -Encoding UTF8
  $u = $cn.CreateCommand(); $u.CommandText = "UPDATE Item_Catalog SET itm_srvc=__VALUE__ WHERE itm_id=__ITMID__ AND itm_srvc=__OLD__"
  $n = $u.ExecuteNonQuery()
  ('rows affected = ' + $n) | Add-Content -LiteralPath $out -Encoding UTF8
  if ($n -ne 1) { ('WARNING: expected exactly 1 row, got ' + $n) | Add-Content -LiteralPath $out -Encoding UTF8 }
  $a = $cn.CreateCommand(); $a.CommandText = "SELECT itm_srvc FROM Item_Catalog WHERE itm_id=__ITMID__"
  ('AFTER itm_srvc = ' + $a.ExecuteScalar()) | Add-Content -LiteralPath $out -Encoding UTF8
  $cn.Close()
} catch { ('FAILED: ' + $_.Exception.Message) | Add-Content -LiteralPath $out -Encoding UTF8 }
'=== end ===' | Add-Content -LiteralPath $out -Encoding UTF8
'@
$psRun = $psRun.Replace('__OUTFILE__', $outFile).Replace('__ITMID__', "$ItmId").Replace('__VALUE__', "$Value").Replace('__OLD__', "$old")
[IO.File]::WriteAllText($runFile, $psRun, (New-Object System.Text.UTF8Encoding($false)))

$task = "phx_srvc_" + (Get-Random -Maximum 99999)
try {
  L ("item " + $ItmId + ": setting itm_srvc from " + $old + " to " + $Value + " on MAMORA (as SYSTEM)...")
  & schtasks /create /tn $task /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$runFile`"" /sc once /st 23:59 /ru SYSTEM /rl HIGHEST /f | Out-Null
  & schtasks /run /tn $task | Out-Null
  $waited = 0
  while (-not (Test-Path $outFile) -and $waited -lt 60) { Start-Sleep -Seconds 2; $waited += 2 }
  Start-Sleep -Seconds 3
  if (Test-Path $outFile) {
    L "output:"
    Get-Content $outFile | Where-Object { $_.Trim() } | ForEach-Object { "    $_" }
  }
  else { L "WARNING: no output -- the task probably did not run." }
}
finally {
  & schtasks /delete /tn $task /f 2>$null | Out-Null
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
