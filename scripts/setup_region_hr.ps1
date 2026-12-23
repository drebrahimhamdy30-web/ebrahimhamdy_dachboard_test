# setup_region_hr.ps1 — تحويل مهمة مناطق العملاء على الماستر لطابور نظام HR (مرة واحدة — Run as Administrator).
# ───────────────────────────────────────────────────────────────────────────
# قرار المالك 2026-12-23. بيعمل:
#   1) تنزيل region_writeback_hr.ps1 في C:\phalix (بكسر الكاش).
#   2) Phalix_Region_Apply بتشغّل السكربت الجديد كل دقيقة (نفس ملفات الباسوورد المشفّر rw.sec / rw.key).
#   3) إيقاف Phalix_Region_Sync (HR بقى بيقرا العناوين من الماستر بنفسه) — بتتوقف مش بتتمسح، للرجوع.
#   4) حماية المهمة: مهلة 5 دقايق + مايشتغلش مرتين في نفس الوقت + إعادة تشغيل لوحدها 3 مرات (كل دقيقة) لو فشلت.
# الرجوع لفاليكس: schtasks /change /tn Phalix_Region_Sync /enable  +  setup_region_tasks.ps1 من جديد.

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function L($m){ Write-Host $m }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { L "وقّف: افتح PowerShell كـ(Run as Administrator)."; exit 1 }
$dir = "C:\phalix"
if (-not (Test-Path "$dir\rw.sec") -or -not (Test-Path "$dir\rw.key")) { L "وقّف: ملفات الباسوورد (rw.sec / rw.key) مش موجودة في $dir"; exit 1 }
if (-not (Test-Path "$dir\tools\ibnsina.local.json")) { L "وقّف: $dir\tools\ibnsina.local.json مش موجود (فيه hrUrl و hrSyncKey)"; exit 1 }

# 1) تنزيل السكربت
$u = "https://raw.githubusercontent.com/drebrahimhamdy30-web/ebrahimhamdy_dachboard/main/scripts/region_writeback_hr.ps1?x=" + (Get-Random)
Invoke-WebRequest -UseBasicParsing -Uri $u -OutFile "$dir\region_writeback_hr.ps1"
L "✓ اتنزّل region_writeback_hr.ps1"

# 2) المهمة كل دقيقة على السكربت الجديد
$cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $dir\region_writeback_hr.ps1 -PasswordFile $dir\rw.sec -KeyFile $dir\rw.key -Apply"
& schtasks /create /tn "Phalix_Region_Apply" /tr $cmd /sc minute /mo 1 /ru SYSTEM /rl HIGHEST /f | Out-Null
L "✓ Phalix_Region_Apply بقت على طابور HR (كل دقيقة)"

# 3) إيقاف المزامنة القديمة
try { & schtasks /end /tn "Phalix_Region_Sync" 2>$null | Out-Null } catch {}
try { & schtasks /change /tn "Phalix_Region_Sync" /disable | Out-Null; L "✓ Phalix_Region_Sync اتوقفت" } catch { L "ℹ️ Phalix_Region_Sync مش موجودة" }

# 4) الحماية + إعادة التشغيل لوحدها
$t = Get-ScheduledTask -TaskName "Phalix_Region_Apply"
$t.Settings.ExecutionTimeLimit = "PT5M"
$t.Settings.MultipleInstances = "IgnoreNew"
$t.Settings.RestartCount = 3
$t.Settings.RestartInterval = "PT1M"
Set-ScheduledTask -InputObject $t | Out-Null
L "✓ الحماية: مهلة 5 دقايق، نسخة واحدة، وإعادة تشغيل 3 مرات لو فشلت"

& schtasks /run /tn "Phalix_Region_Apply" | Out-Null
L ""
L "تمام. خلال دقيقة شاشة «تعيين مناطق العملاء» في HR هتكتب «آخر تشغيل لمهمة الكتابة على الماستر: من 0 دقيقة»."
L "للمتابعة:  schtasks /query /tn Phalix_Region_Apply /v /fo LIST"
