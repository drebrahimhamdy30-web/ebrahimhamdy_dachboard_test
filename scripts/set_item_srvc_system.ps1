# set_item_srvc_system.ps1
# يغيّر علامة «صنف خدمة» (Item_Catalog.itm_srvc) لصنف واحد بالظبط على المعمورة (localhost).
# بينفّذ كـNT AUTHORITY\SYSTEM (sysadmin) عبر مهمة مؤقتة — نفس نمط grant_wallet_writer_system.ps1
# المجرَّب. اتصال localhost Integrated Security = SYSTEM = sysadmin، فمفيش باسورد ولا جرانت.
#
# الاستخدام (على الماستر، PowerShell كـRun as Administrator):
#   شيل علامة الخدمة:   .\set_item_srvc_system.ps1            (Value=0 الافتراضي)
#   رجّعها بعد المرتجع:  .\set_item_srvc_system.ps1 -Value 1
#
# محصور: WHERE itm_id=<ItmId> AND itm_srvc=<العكس> — صف واحد، عمود واحد، مفيش غيره.
param(
  [long]$ItmId = 72109,
  [ValidateSet(0, 1)][int]$Value = 0   # 0 = شيل الخدمة (للمرتجع) · 1 = رجّعها خدمة
)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function L($m) { Write-Host ("{0}  {1}" -f (Get-Date -Format 'HH:mm:ss'), $m) }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { L "وقّف: افتح PowerShell كـ(Run as Administrator) الأول."; exit 1 }

$old = 1 - $Value
$tmp = Join-Path $env:TEMP ("phx_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$outFile = Join-Path $tmp "out.txt"
$runFile = Join-Path $tmp "run.ps1"

# ⚠️ كتلة حرفية @'...'@ — المتغيّرات مش بتتفك هنا؛ القيم بتتحقن بعلامات نائبة بس.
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
  L "الصنف $ItmId : هغيّر itm_srvc من $old لـ$Value على المعمورة (كـSYSTEM)..."
  & schtasks /create /tn $task /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$runFile`"" /sc once /st 23:59 /ru SYSTEM /rl HIGHEST /f | Out-Null
  & schtasks /run /tn $task | Out-Null
  $waited = 0
  while (-not (Test-Path $outFile) -and $waited -lt 60) { Start-Sleep -Seconds 2; $waited += 2 }
  Start-Sleep -Seconds 3
  if (Test-Path $outFile) {
    L "الناتج:"
    Get-Content $outFile | Where-Object { $_.Trim() } | ForEach-Object { "    $_" }
  }
  else { L "⚠️ مطلعش ناتج — المهمة غالبًا ماشتغلتش." }
}
finally {
  & schtasks /delete /tn $task /f 2>$null | Out-Null
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
