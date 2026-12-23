# region_writeback_hr.ps1 — كتابة مناطق العملاء في eplus (الماستر) من طابور نظام HR.
# ───────────────────────────────────────────────────────────────────────────
# قرار المالك 2026-12-23: «تعيين مناطق العملاء» اتنقلت لـHR بنفس طريقة فاليكس — الكتابة والنشر للفروع فاضلين هنا
# (نفس منطق region_writeback.ps1 المتجرّب)، بس الطابور بقى في HR، ومهمة المزامنة اتشالت (HR بيقرا الماستر بنفسه).
#
# كل تشغيلة (المهمة Phalix_Region_Apply كل دقيقة):
#   1) نبضة لـHR (ping) — HR بينبّه لو السكربت سكت 10 دقايق.
#   2) يسحب التعيينات المستنية (queue) ويكتب cd_region_id على سطر العنوان بالظبط (cd_cust_id + cd_id).
#   3) إشارة «Edit Customer» في Replication_Trans عشان الفروع تسحب العميل بمنطقته.
#   4) يرجّع النتيجة لكل تعيين (result) — اتكتب / فشل بالسبب.
#
# ⚠️ الربط بالرقم الداخلي للعميل (cust_id) مش الكود: Customer_Delivery.cd_cust_id و Replication_Trans.general_id
#    = cust_id (اتأكد 2026-12-23). region_writeback.ps1 القديم كان بيستخدم الكود.
# الأمان: الكتابة على سطر منطقته فاضية بس، إلا التعديل الصريح (overwrite) من شاشة «تعديل منطقة عميل».
# الإعدادات: hrUrl + hrSyncKey من C:\phalix\tools\ibnsina.local.json (نفس ملف سكربتات الماستر — مستثنى من git).
#
# التشغيل يدوي للتجربة (عرض بس — مابيكتبش ولا بيرجّع نتايج):
#   .\region_writeback_hr.ps1 -PasswordFile C:\phalix\rw.sec -KeyFile C:\phalix\rw.key
# كتابة فعلية (زي المهمة):
#   .\region_writeback_hr.ps1 -PasswordFile C:\phalix\rw.sec -KeyFile C:\phalix\rw.key -Apply

param(
  [string]$Server = "localhost,1433",
  [string]$User   = "phalix_writer",
  [System.Security.SecureString]$Password,
  [string]$PasswordFile,
  [string]$KeyFile,
  [string]$Config = "C:\phalix\tools\ibnsina.local.json",
  [string]$ReplUid = "1",
  [int]$Max = 100,
  [switch]$Apply
)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function L($m){ Write-Host ("{0}  {1}" -f (Get-Date -Format 'HH:mm:ss'), $m) }

# ── إعدادات HR ──
if (-not (Test-Path $Config)) { L "وقّف: ملف الإعدادات مش موجود: $Config"; exit 1 }
$cfg = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json
$hrUrl = ([string]$cfg.hrUrl).TrimEnd('/')
$hrKey = [string]$cfg.hrSyncKey
if ([string]::IsNullOrWhiteSpace($hrUrl) -or [string]::IsNullOrWhiteSpace($hrKey)) { L "وقّف: hrUrl / hrSyncKey ناقصين في $Config"; exit 1 }
$rpcBase = "$hrUrl/api/web/integrations/customer-regions/rpc/"
# القراءة بـIWR+ConvertFrom-Json (IRM القديم على الماستر بيفسّر الـJSON غلط) والجسم بايتات UTF-8 (العربي)
function Rpc($fn, $obj){
  $body = @{ p_key = $hrKey }
  if ($obj) { foreach ($k in $obj.Keys) { $body[$k] = $obj[$k] } }
  $t = (Invoke-WebRequest -Method Post -Uri ($rpcBase + $fn) -ContentType 'application/json; charset=utf-8' `
         -Body ([Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Compress -Depth 5))) -UseBasicParsing -TimeoutSec 30).Content
  if ([string]::IsNullOrWhiteSpace($t)) { return $null } else { return ($t | ConvertFrom-Json) }
}

# ── باسورد حساب الكتابة (نفس ملفات المهمة القديمة) ──
if (-not $Password -and $PasswordFile -and (Test-Path $PasswordFile)) {
  try {
    $enc = (Get-Content $PasswordFile -Raw).Trim()
    if ($KeyFile -and (Test-Path $KeyFile)) { $Password = $enc | ConvertTo-SecureString -Key (Get-Content $KeyFile -Encoding Byte) }
    else { $Password = $enc | ConvertTo-SecureString }
  } catch { L "وقّف: فشل قراءة ملف الباسوورد المشفّر."; exit 1 }
}
if (-not $Password) { $Password = Read-Host "باسورد phalix_writer" -AsSecureString }
$pw = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password))
if ([string]::IsNullOrWhiteSpace($pw)) { L "وقّف: الباسورد فاضى."; exit 1 }

# ── eplus ──
$cn = New-Object System.Data.SqlClient.SqlConnection("Server=$Server;Database=Genius;User ID=$User;Password=$pw;Connect Timeout=25")
try { $cn.Open() } catch {
  L "فشل الاتصال بـeplus: $($_.Exception.Message)"
  try { [void](Rpc 'ping' @{ info = @{ error = 'eplus: ' + $_.Exception.Message } }) } catch {}
  exit 1
}
function NonQuery($sql, $params){ $c = $cn.CreateCommand(); $c.CommandText = $sql; foreach ($k in $params.Keys) { [void]$c.Parameters.AddWithValue($k, $params[$k]) }; return $c.ExecuteNonQuery() }

L ("البدء — " + $(if ($Apply) { "كتابة" } else { "عرض بس (من غير -Apply)" }))
if (-not $Apply) {
  [void](Rpc 'ping' @{ info = @{ mode = 'dry-run' } })
  L "عرض بس: النبضة اتبعتت، ومفيش سحب للطابور. شغّل بـ-Apply للكتابة."
  $cn.Close(); exit 0
}

$q = Rpc 'queue' @{ limit = $Max; info = @{ host = $env:COMPUTERNAME } }
$rows = @($q.rows | Where-Object { $_ -and $_.id })
L ("تعيينات مستنية: " + $rows.Count)
$done = 0; $failed = 0; $signaled = @{}
foreach ($r in $rows) {
  $id = [int]$r.id; $cid = [int]$r.custId; $cd = [int]$r.cdId; $dc = [int]$r.dcId; $ovw = ($r.overwrite -eq $true)
  try {
    if ($ovw) {
      $n = NonQuery "UPDATE Customer_Delivery SET cd_region_id=@dc, sec_update_uid='region_writeback', sec_update_date=GETDATE() WHERE cd_cust_id=@c AND cd_id=@cd" @{ '@dc' = $dc; '@c' = $cid; '@cd' = $cd }
    } else {
      $n = NonQuery "UPDATE Customer_Delivery SET cd_region_id=@dc, sec_update_uid='region_writeback', sec_update_date=GETDATE() WHERE cd_cust_id=@c AND cd_id=@cd AND (cd_region_id IS NULL OR cd_region_id=0)" @{ '@dc' = $dc; '@c' = $cid; '@cd' = $cd }
    }
    if ($n -eq 0) {
      $note = $(if ($ovw) { "العنوان مش موجود في eplus" } else { "العنوان اتحدّدت منطقته قبل كده أو مش موجود" })
      [void](Rpc 'result' @{ id = $id; ok = $false; note = $note })
      L ("  [$cid/$cd] ✗ $note"); $failed++; continue
    }
    # إشارة الريبليكشن (مرة لكل عميل في التشغيلة) — الفروع بتعيد سحب العميل بعناوينه
    if (-not $signaled.ContainsKey([string]$cid)) {
      [void](NonQuery "INSERT INTO Replication_Trans (trans_typ_1,trans_typ_2,store_id,itm_id,class_id,class_id_ext1,class_id_ext2,itm_qty,general_id,general_name,trans_qry,store_id2,itm_expire,sec_insert_date,sec_insert_uid,form_nm,ePlusVersion) VALUES (7,2,0,0,0,0,0,0,@g,'Edit Customer','',0,NULL,getdate(),@u,'Add_edit_customer_ar',NULL)" @{ '@g' = $cid; '@u' = $ReplUid })
      $signaled[[string]$cid] = $true
    }
    [void](Rpc 'result' @{ id = $id; ok = $true; note = ("اتكتب ($n سطر) واتبعت للفروع") })
    L ("  [$cid/$cd] ✓ " + [string]$r.regionName); $done++
  } catch {
    $msg = $_.Exception.Message
    try { [void](Rpc 'result' @{ id = $id; ok = $false; note = ("خطأ: " + $msg) }) } catch {}
    L ("  [$cid/$cd] ✗ خطأ: $msg"); $failed++
  }
}
$cn.Close()
L ("انتهى — اتكتب: $done | فشل: $failed")
