<#
  تركيب «عامل فحص التوفر» على جهاز الماستر (قرار المالك 2026-12-03)
  ───────────────────────────────────────────────────────────────────
  بيسجّل مهمة مجدولة PhalixAvailAgent بتشغّل tools\avail_agent.js مع تسجيل دخول المستخدم
  (لازم جلسة المستخدم عشان شبابيك كروم فارما تبان ويقدر يسجّل فيها دخول)، وبتعيد التشغيل لو وقع.
  السجل: logs\avail_agent.log جنب فولدر الريبو.

  التشغيل (PowerShell عادي، من فولدر الريبو):
    .\tools\avail_agent_setup.ps1            ← تركيب/تحديث المهمة وتشغيلها
    .\tools\avail_agent_setup.ps1 -Login     ← يفتح كروم حسابات فارما عشان تسجّل الدخول (مرة)
    .\tools\avail_agent_setup.ps1 -Remove    ← شيل المهمة
#>
param([switch]$Login, [switch]$Remove)
$ErrorActionPreference = 'Stop'
$TaskName = 'PhalixAvailAgent'
$Repo = Split-Path -Parent $PSScriptRoot
$Agent = Join-Path $PSScriptRoot 'avail_agent.js'
$Node = (Get-Command node -ErrorAction SilentlyContinue).Source
if (-not $Node) { $Node = 'C:\Program Files\nodejs\node.exe' }
if (-not (Test-Path $Node)) { throw "Node مش موجود — ركّب Node 22 أو أحدث" }
$ver = (& $Node -v).TrimStart('v').Split('.')[0]
if ([int]$ver -lt 22) { throw "Node $ver قديم — عامل الفحص محتاج 22 أو أحدث (WebSocket)" }

if ($Remove) {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "اتشالت المهمة $TaskName"
  return
}
if ($Login) {
  & $Node $Agent --pharma-login
  Write-Host 'سجّل الدخول في كل شباك كروم اتفتح بحساب الفرع بتاعه، وسيب الشبابيك مفتوحة.'
  return
}

$LogDir = Join-Path $Repo 'logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Log = Join-Path $LogDir 'avail_agent.log'
# من غير شباك ظاهر (الشباك كان بيتقفل بالغلط فالعامل يقف)، والمشغّل بيرجّعه لوحده لو وقف
$Runner = Join-Path $PSScriptRoot 'avail_agent_run.ps1'
$cmd = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Runner`""
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $cmd -WorkingDirectory $Repo
# أي نسخة قديمة شغالة (المهمة أو العامل نفسه) تقف الأول عشان مايبقوش اتنين على نفس شبابيك كروم
Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like '*avail_agent.js*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) `
  -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
Write-Host "اتسجّلت المهمة $TaskName واشتغلت — السجل: $Log"
Write-Host 'لو أول مرة: شغّل .\tools\avail_agent_setup.ps1 -Login وسجّل دخول حسابات فارما.'
