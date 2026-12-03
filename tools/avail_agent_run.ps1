<#
  مشغّل «عامل فحص التوفر» من المهمة المجدولة (من غير شباك ظاهر): بيشغّل avail_agent.js، ولو وقف لأي سبب
  (خطأ، أو حد قفله) بيرجّعه بعد 10 ثواني. السجل في logs\avail_agent.log جنب فولدر الريبو.
  اقراه بـ: Get-Content C:\phalix\dashboard\logs\avail_agent.log -Tail 20 -Encoding UTF8
#>
$Repo = Split-Path -Parent $PSScriptRoot
$Agent = Join-Path $PSScriptRoot 'avail_agent.js'
$Node = (Get-Command node -ErrorAction SilentlyContinue).Source
if (-not $Node) { $Node = 'C:\Program Files\nodejs\node.exe' }
$LogDir = Join-Path $Repo 'logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Log = Join-Path $LogDir 'avail_agent.log'
while ($true) {
  # التحويل بـ cmd عشان السجل يفضل UTF-8 (تحويل PowerShell 5.1 بيكتب UTF-16)
  & cmd.exe /c "`"$Node`" `"$Agent`" >> `"$Log`" 2>&1"
  Start-Sleep -Seconds 10
}
