#!/system/bin/sh

# ==============================================================================
# FALCON INTEGRITY FIX — مواءمة معرّف الشركة في شهادة التعتيد مع الكيبوكس النشط
# المطور: ABUFARID | تليجرام: @FALCON_KERNEL
#
# الخلفية:
#   محرك TrickyStore OSS يبني شهادة التعتيد من حقول الأجهزة التي يرسلها
#   keystore2، وهي مأخوذة من خصائص ro.product.*_for_attestation (أو
#   ro.product.vendor.* كبديل). وكيبوكس RKP يحمل اسم الشركة في الامتداد
#   1.3.6.1.4.1.11129.2.1.30 داخل الشهادة الورقية (map[3]).
#   إذا اختلف اسم الشركة في الشهادة عن اسم الشركة داخل الكيبوكس، ترفض
#   جوجل الاعتماد القوي ويعود Play Integrity إلى BASIC.
#
#   هذا السكربت يقرأ map[3] من الكيبوكس النشط فعلياً، ويضبط
#   ro.product.manufacturer_for_attestation ليطابقه. لا يغيّر الكيبوكس نفسه،
#   ولا يغيّر ro.product.manufacturer العام أو brand (حتى لا تتأثر الكاميرا
#   ولا تطبيقات البنوك ولا بصمة PIF).
#
# الاستخدام:
#   sh falcon_rkp_mfr.sh          # يطبّق الآن
#   sh falcon_rkp_mfr.sh boot     # وضع الإقلاع (صامت)
#   sh falcon_rkp_mfr.sh status   # يعرض الحالة بلا تعديل
#
# السجل: /data/adb/falcon/rkp_mfr.log
# ==============================================================================

MODDIR="${0%/*}"
[ -n "$MODDIR" ] && [ -d "$MODDIR" ] || MODDIR="/data/adb/modules/falcon_integrity_fix"

MODE="${1:-apply}"
STATE_DIR="/data/adb/falcon"
STATE_FILE="$STATE_DIR/rkp_mfr"
LOG_FILE="$STATE_DIR/rkp_mfr.log"

log_msg() {
    mkdir -p "$STATE_DIR" 2>/dev/null
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo boot)" "$*" >> "$LOG_FILE" 2>/dev/null
    # تدوير السجل إن كبر (مرة واحدة لكل إقلاع تقريباً)
    _sz=$(wc -c < "$LOG_FILE" 2>/dev/null | tr -d ' ')
    case "$_sz" in
        ''|*[!0-9]*) ;;
        *) if [ "$_sz" -gt 65536 ]; then
               tail -c 32768 "$LOG_FILE" > "$LOG_FILE.tmp" 2>/dev/null && mv -f "$LOG_FILE.tmp" "$LOG_FILE" 2>/dev/null
           fi ;;
    esac
}

# --- تحديد الكيبوكس النشط (نفس أولوية المحرك) ---
KB=""
for C in \
    /data/adb/tricky_store/keybox.xml \
    /data/adb/teesim/keybox.xml \
    /data/misc/keystore/omk/keybox.xml \
    "$MODDIR/keybox.xml"
do
    [ -s "$C" ] || continue
    KB="$C"
    break
done

if [ -z "$KB" ]; then
    log_msg "NO_KEYBOX — لم يُعثر على كيبوكس نشط؛ لم يُغيّر شيء"
    [ "$MODE" = "status" ] && echo "KEYBOX="
    exit 0
fi

# --- أدوات مساعدة (نظام أندرويد أولاً، ثم busybox المرفق) ---
BB=""
[ -x "$MODDIR/busybox" ] && BB="$MODDIR/busybox"

# استخراج أول شهادة (الورقية) من XML وتحويلها إلى DER ثم إلى بايتات hex
B64=$(awk '
    /-----BEGIN CERTIFICATE-----/ { on = 1; next }
    on && /-----END CERTIFICATE-----/ { exit }
    on { gsub(/[ \t\r]/, ""); printf "%s", $0 }
' "$KB" 2>/dev/null)
if [ -z "$B64" ]; then
    log_msg "PARSE_FAIL — لا توجد شهادة PEM في $KB"
    [ "$MODE" = "status" ] && { echo "KEYBOX=$KB"; echo "RKP_MANUFACTURER="; }
    exit 0
fi

DERCMD=""
if printf 'QQ==' | base64 -d >/dev/null 2>&1; then
    DERCMD="base64"
elif [ -n "$BB" ] && printf 'QQ==' | "$BB" base64 -d >/dev/null 2>&1; then
    DERCMD="$BB base64"
else
    log_msg "NO_BASE64 — تعذّر فك ترميز الشهادة"
    exit 0
fi

ODCMD=""
if printf 'A' | od -An -v -tx1 2>/dev/null | grep -q '41'; then
    ODCMD="od"
elif [ -n "$BB" ] && printf 'A' | "$BB" od -An -v -tx1 2>/dev/null | grep -q '41'; then
    ODCMD="$BB od"
else
    log_msg "NO_OD — تعذّر تحويل الشهادة"
    exit 0
fi

# قارئ CBOR مصغّر: يبحث عن OID 1.3.6.1.4.1.11129.2.1.30 ثم map[3] (نص)
MFR=$(printf '%s' "$B64" | $DERCMD -d 2>/dev/null | $ODCMD -An -v -tx1 2>/dev/null | awk '
function hex2dec(h,    i, c, v) {
  v = 0
  for (i = 1; i <= length(h); i++) {
    c = substr(h, i, 1)
    v = v * 16 + index("0123456789abcdef", c) - 1
  }
  return v
}
function read_uint(ai,    n, val, k) {
  if (ai < 24) return ai
  if (ai == 24) n = 1
  else if (ai == 25) n = 2
  else if (ai == 26) n = 4
  else if (ai == 27) n = 8
  else return -1
  val = 0
  for (k = 0; k < n; k++) {
    if (pos > total) return -1
    val = val * 256 + b[pos++]
  }
  return val
}
function skip_cbor(    ib, mt, ai, len, k) {
  if (pos > total) return 0
  ib = b[pos++]
  mt = int(ib / 32)
  ai = ib % 32
  if (mt == 0 || mt == 1) return (read_uint(ai) >= 0)
  if (mt == 2 || mt == 3) {
    len = read_uint(ai)
    if (len < 0) return 0
    pos += len
    return (pos <= total + 1)
  }
  if (mt == 4) {
    len = read_uint(ai)
    if (len < 0) return 0
    for (k = 0; k < len; k++) if (!skip_cbor()) return 0
    return 1
  }
  if (mt == 5) {
    len = read_uint(ai)
    if (len < 0) return 0
    for (k = 0; k < len; k++) {
      if (!skip_cbor()) return 0
      if (!skip_cbor()) return 0
    }
    return 1
  }
  if (mt == 6) {
    if (read_uint(ai) < 0) return 0
    return skip_cbor()
  }
  if (mt == 7) {
    if (ai < 24) return 1
    if (ai == 24) pos += 1
    else if (ai == 25) pos += 2
    else if (ai == 26) pos += 4
    else if (ai == 27) pos += 8
    else return 0
    return (pos <= total + 1)
  }
  return 0
}
{
  for (i = 1; i <= NF; i++) b[++total] = hex2dec(tolower($i))
}
END {
  split("6 10 43 6 1 4 1 214 121 2 1 30", oid, " ")
  for (i = 1; i <= total - 15; i++) {
    ok = 1
    for (j = 1; j <= 12; j++) {
      if (b[i + j - 1] != oid[j] + 0) { ok = 0; break }
    }
    if (!ok) continue
    pos = i + 12
    if (pos + 2 <= total && b[pos] == 1 && b[pos + 1] == 1) pos += 3
    if (pos > total || b[pos] != 4) continue
    pos++
    if (pos > total) continue
    lb = b[pos++]
    if (lb >= 128) pos += (lb - 128)
    if (pos <= total && b[pos] == 4) {
      pos++
      lb = b[pos++]
      if (lb >= 128) pos += (lb - 128)
    }
    if (pos > total) continue
    ib = b[pos++]
    if (int(ib / 32) != 5) continue
    pairs = read_uint(ib % 32)
    if (pairs < 0) continue
    for (p = 0; p < pairs; p++) {
      if (pos > total) break
      kib = b[pos++]
      kmt = int(kib / 32)
      kai = kib % 32
      if (kmt == 0) {
        key = read_uint(kai)
        if (key == 3) {
          if (pos > total) break
          vib = b[pos++]
          if (int(vib / 32) == 3) {
            vlen = read_uint(vib % 32)
            if (vlen > 0 && pos + vlen - 1 <= total) {
              out = ""
              for (c = 0; c < vlen; c++) out = out sprintf("%c", b[pos + c])
              print out
              exit 0
            }
          }
          break
        } else {
          if (!skip_cbor()) break
        }
      } else {
        pos--
        if (!skip_cbor()) break
        if (!skip_cbor()) break
      }
    }
  }
}
' 2>/dev/null)

MFR=$(printf '%s' "$MFR" | tr -d '\r\n' 2>/dev/null)

# --- التحقق من الاسم (نفس قواعد أدوات RKP المجتمعية: حتى 48 حرفاً) ---
VALID=1
[ -n "$MFR" ] || VALID=0
[ "$VALID" = "1" ] && [ "${#MFR}" -gt 48 ] && VALID=0
[ "$VALID" = "1" ] && printf '%s' "$MFR" | grep -q '[^A-Za-z0-9._ -]' && VALID=0

if [ "$VALID" != "1" ]; then
    log_msg "NO_RKP_MFR — $KB لا يحمل map[3] صالحاً (كيبوكس غير RKP؟)؛ لم يُغيّر شيء"
    [ "$MODE" = "status" ] && {
        echo "KEYBOX=$KB"
        echo "RKP_MANUFACTURER="
        echo "ATTEST_MANUFACTURER=$(getprop ro.product.manufacturer_for_attestation 2>/dev/null)"
    }
    exit 0
fi

# --- تحديد resetprop ---
RP=""
for P in /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /data/adb/magisk/resetprop; do
    [ -x "$P" ] && { RP="$P"; break; }
done
[ -n "$RP" ] || RP=$(command -v resetprop 2>/dev/null)

CUR=$(getprop ro.product.manufacturer_for_attestation 2>/dev/null)
CHANGED=0

if [ "$MODE" != "status" ]; then
    if [ -n "$RP" ]; then
        if [ "$CUR" != "$MFR" ]; then
            if "$RP" -n ro.product.manufacturer_for_attestation "$MFR" >/dev/null 2>&1; then
                CHANGED=1
                log_msg "SET manufacturer_for_attestation='$MFR' (كان '${CUR:-<unset>}') من $KB"
            else
                log_msg "FAIL_SET manufacturer_for_attestation='$MFR' (resetprop=$RP)"
            fi
        else
            log_msg "OK manufacturer_for_attestation='$MFR' مطابق مسبقاً ($KB)"
        fi
    else
        log_msg "NO_RESETPROP — تعذّر ضبط manufacturer_for_attestation='$MFR'"
    fi

    mkdir -p "$STATE_DIR" 2>/dev/null
    printf '%s\n' "$MFR" > "$STATE_FILE" 2>/dev/null
    chmod 600 "$STATE_FILE" 2>/dev/null
    printf '%s\n' "$KB" > "$STATE_FILE.kb" 2>/dev/null
    chmod 600 "$STATE_FILE.kb" 2>/dev/null

    # إعادة تشغيل عملية التعتيد فقط عند تغيير فعلي وفي وضع التطبيق الصريح
    # (المستخدم/التبديل الساخن)، لأن Java يخزّن Build.MANUFACTURER_FOR_ATTESTATION
    # عند بدء العملية. عند الإقلاع لا تكون GMS عاملة بعد، فلا داعي للقتل.
    if [ "$CHANGED" = "1" ] && [ "$MODE" = "apply" ]; then
        if command -v killall >/dev/null 2>&1; then
            killall -9 com.google.android.gms.unstable 2>/dev/null
        elif command -v pkill >/dev/null 2>&1; then
            pkill -9 -f com.google.android.gms.unstable 2>/dev/null
        elif [ -n "$BB" ] && [ -x "$BB" ]; then
            "$BB" killall -9 com.google.android.gms.unstable 2>/dev/null
        fi
        log_msg "GMS_RESTART — أُعيد تشغيل عملية التعتيد لتقرأ الخاصية الجديدة"
    fi
fi

if [ "$MODE" = "status" ]; then
    echo "KEYBOX=$KB"
    echo "RKP_MANUFACTURER=$MFR"
    echo "ATTEST_MANUFACTURER=$CUR"
    echo "GLOBAL_MANUFACTURER=$(getprop ro.product.manufacturer 2>/dev/null)"
    echo "RESETPROP=${RP:-none}"
    echo "CHANGED=$CHANGED"
fi

exit 0
