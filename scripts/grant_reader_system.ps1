# grant_reader_system.ps1
# بيعمل حساب القراءة فقط phalix_reader على قاعدة Genius في السيرفر اللي بيتشغّل عليه (سيرفر فرع)،
# بنفس الباسورد اللي على الماستر — عشان المراجعة تقرا مبيعات وتكلفة الفرع (المبيعات محلية في كل فرع
# ومابتتنقلش للماستر).
#   - db_datareader بس: قراءة، مفيش أي كتابة أو تعديل بيانات.
#   - لو الحساب موجود: بيظبط الباسورد ويتأكد من الصلاحية (مفيش تكرار).
#
# نفس أسلوب grant_wallet_writer_system.ps1 (اللي ثبت إنه شغّال على سيرفرات الفروع): مهمة مؤقتة بحساب
# NT AUTHORITY\SYSTEM بتشغّل powershell.exe (مش bat ولا osql — بيرجّعوا 0xC0000142 على بعض الفروع)،
# لأن مستخدم الويندوز مش sysadmin على SQL. صيغة SQL 2000 (sp_addlogin / sp_grantdbaccess / sp_addrolemember).
# الباسورد مابيتكتبش في أي ملف دائم: ملف مؤقت في TEMP بيتمسح في finally.
#
# يتطلب: PowerShell كـ(Run as Administrator) على سيرفر الفرع نفسه.
# الباسورد: نفس باسورد phalix_reader على الماستر (C:\ProgramData\phalix\pw.txt على MASTER).
# التشغيل:  .\grant_reader_system.ps1

param([System.Security.SecureString]$ReaderPassword)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function L($m){ Write-Host ("{0}  {1}" -f (Get-Date -Format 'HH:mm:ss'), $m) }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { L "وقّف: افتح PowerShell كـ(Run as Administrator) الأول."; exit 1 }

if (-not $ReaderPassword) { $ReaderPassword = Read-Host "باسورد phalix_reader (نفس اللي على الماستر)" -AsSecureString }
$pw = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($ReaderPassword))
if ([string]::IsNullOrWhiteSpace($pw)) { L "وقّف: الباسورد فاضي."; exit 1 }

$tmp = Join-Path $env:TEMP ("phx_" + [guid]::NewGuid().ToString("N").Substring(0,8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$outFile = Join-Path $tmp "out.txt"
$pwFile  = Join-Path $tmp "pw.txt"
[IO.File]::WriteAllText($pwFile, $pw, (New-Object System.Text.UTF8Encoding($false)))

# ⚠️ الكتلة دي حرفية (@'...'@) عشان المتغيّرات تتفك جوّه مهمة SYSTEM مش هنا؛ المسارات بس بتتحقن بعلامات نائبة.
$psRun = @'
$out = '__OUTFILE__'
$pw  = [IO.File]::ReadAllText('__PWFILE__')
$q   = $pw.Replace("'", "''")
'=== start ' + (Get-Date -Format 'HH:mm:ss') + ' ===' | Set-Content -LiteralPath $out -Encoding UTF8
try {
  $cn = New-Object System.Data.SqlClient.SqlConnection('Server=localhost,1433;Database=master;Integrated Security=SSPI;Connect Timeout=20')
  $cn.Open()
  function Run($sql, $label) {
    try { $c = $cn.CreateCommand(); $c.CommandText = $sql; [void]$c.ExecuteNonQuery(); ('OK   ' + $label) | Add-Content -LiteralPath $out -Encoding UTF8 }
    catch { ('FAIL ' + $label + ' -> ' + $_.Exception.Message) | Add-Content -LiteralPath $out -Encoding UTF8 }
  }
  $w = $cn.CreateCommand(); $w.CommandText = "SELECT SUSER_SNAME()+' | '+@@SERVERNAME"
  ('connected as: ' + $w.ExecuteScalar()) | Add-Content -LiteralPath $out -Encoding UTF8
  $e = $cn.CreateCommand(); $e.CommandText = "SELECT COUNT(*) FROM master.dbo.syslogins WHERE name = 'phalix_reader'"
  if ([int]$e.ExecuteScalar() -gt 0) {
    Run ("EXEC sp_password NULL, '" + $q + "', 'phalix_reader'") 'login exists -> password set'
  } else {
    Run ("EXEC sp_addlogin 'phalix_reader', '" + $q + "', 'Genius'") 'create login phalix_reader'
  }
  $u = $cn.CreateCommand(); $u.CommandText = "SELECT COUNT(*) FROM Genius.dbo.sysusers WHERE name = 'phalix_reader'"
  if ([int]$u.ExecuteScalar() -eq 0) { Run "USE Genius; EXEC sp_grantdbaccess 'phalix_reader'" 'grant db access on Genius' }
  else { 'OK   db user exists on Genius' | Add-Content -LiteralPath $out -Encoding UTF8 }
  Run "USE Genius; EXEC sp_addrolemember 'db_datareader', 'phalix_reader'" 'db_datareader on Genius (read only)'
  $cn.Close()
} catch { ('CONNECT FAILED: ' + $_.Exception.Message) | Add-Content -LiteralPath $out -Encoding UTF8 }
'=== end ===' | Add-Content -LiteralPath $out -Encoding UTF8
'@
$psRun = $psRun.Replace('__OUTFILE__', $outFile).Replace('__PWFILE__', $pwFile)
$runFile = Join-Path $tmp "run.ps1"
[IO.File]::WriteAllText($runFile, $psRun, (New-Object System.Text.UTF8Encoding($false)))

$task = "phx_reader_" + (Get-Random -Maximum 99999)
try {
  L "بعمل مهمة مؤقتة تشتغل كـSYSTEM..."
  & schtasks /create /tn $task /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$runFile`"" /sc once /st 23:59 /ru SYSTEM /rl HIGHEST /f | Out-Null
  & schtasks /run /tn $task | Out-Null
  L "بتشغّل وبستنى..."
  $waited = 0
  while (-not ((Test-Path $outFile) -and ((Get-Content $outFile -Raw) -match '=== end ===')) -and $waited -lt 60) { Start-Sleep -Seconds 2; $waited += 2 }
  if (Test-Path $outFile) {
    L "ناتج المهمة:"
    Get-Content $outFile | Where-Object { $_.Trim() } | ForEach-Object { "    $_" }
  } else { L "⚠️ مطلعش ناتج — المهمة غالبًا ماشتغلتش." }
} finally {
  & schtasks /delete /tn $task /f 2>$null | Out-Null
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  L "المهمة والملفات المؤقتة (ومنها الباسورد) اتمسحوا."
}

# تحقق مستقل: الدخول بالحساب الجديد وقراءة جدول من غير أي تعديل
try {
  $cn = New-Object System.Data.SqlClient.SqlConnection("Server=localhost,1433;Database=Genius;User ID=phalix_reader;Password=$pw;Connect Timeout=20")
  $cn.Open()
  $c = $cn.CreateCommand(); $c.CommandText = "SELECT @@SERVERNAME + ' | tables=' + CAST((SELECT COUNT(*) FROM sysobjects WHERE xtype='U') AS varchar(10))"
  L ("✓ phalix_reader بيقرا: " + $c.ExecuteScalar())
  $cn.Close()
  L "تمام. ابلغ إنه خلص — القراءة هتتعمل من جهاز التطوير."
} catch {
  L "❌ التحقق فشل: $($_.Exception.Message)"
  L "   ابعتلي ناتج المهمة فوق."
}
