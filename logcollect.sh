#!/system/bin/sh
# FALCON INTEGRITY FIX - self-reporting diagnostics collector (v1.4)
#
# usage: logcollect.sh [auto|force] [REASON]
#
# Builds one compact, serial-redacted report (device + engine state + codes
# + daemon log + filtered logcat) and delivers it directly to the maintainer
# through a private ntfy.sh topic (never Telegram, never the support group).
#   auto  : gated (6 h between reports, 1 h when the code set is unchanged)
#   force : manual run, ignores the gates
# Reports that cannot be delivered are queued in falcon_logs/pending and
# re-sent on the next run.

CONFIG_DIR=/data/adb/store_falcon
LOGDIR=/data/adb/falcon_logs
PEND="$LOGDIR/pending"
MODDIR="${0%/*}"
MODE="${1:-auto}"
REASON="${2:-}"

RATE=21600
SAME_RATE=3600

mkdir -p "$LOGDIR" "$PEND" 2>/dev/null
chmod 700 "$LOGDIR" 2>/dev/null

# One collector at a time: the self-check and the watchdog can fire at the
# same second; without this lock both raced past the gates and sent duplicate
# reports. A stale lock older than 3 minutes is reclaimed.
LOCK="$LOGDIR/.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  _lts=$(cat "$LOCK/ts" 2>/dev/null)
  _lnow=$(date +%s 2>/dev/null)
  case "$_lts" in ''|*[!0-9]*) _lts=0 ;; esac
  case "$_lnow" in ''|*[!0-9]*) _lnow=0 ;; esac
  if [ "$_lnow" -gt 0 ] && [ $((_lnow - _lts)) -lt 180 ]; then
    exit 0
  fi
  rm -rf "$LOCK" 2>/dev/null
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
date +%s > "$LOCK/ts" 2>/dev/null
trap 'rm -rf "$LOCK" 2>/dev/null' EXIT

logmsg() { log -t FALCON-TRICKY "[report] $*" 2>/dev/null || true; }

# ---------- private delivery topic (ntfy.sh, no Telegram) ----------
TOPIC=""
for f in "$CONFIG_DIR/report_topic.txt" "$MODDIR/report_topic.txt" /data/adb/modules/falcon_integrity_fix/report_topic.txt; do
  [ -s "$f" ] && TOPIC=$(head -n 1 "$f" | tr -d '\r\n ') && [ -n "$TOPIC" ] && break
done

# ---------- device identity ----------
g() { getprop "$1" 2>/dev/null; }
DEVID=$(cat /data/adb/falcon_device_id 2>/dev/null | head -n 1 | tr -d ' \t\r\n')
if [ -z "$DEVID" ]; then
  DEVID=$(cat /proc/sys/kernel/random/uuid 2>/dev/null | tr -d '-')
  case "$DEVID" in
    ''|*[!0-9a-f]*) DEVID="unknown" ;;
    *) DEVID=$(printf '%s' "$DEVID" | cut -c1-16) ;;
  esac
fi
MODEL=$(g ro.product.model)
MANUF=$(g ro.product.manufacturer)
DEVNAME=$(g ro.product.device)
ANDROID=$(g ro.build.version.release)
SDK=$(g ro.build.version.sdk)
ABI=$(g ro.product.cpu.abi)
ABIL=$(g ro.product.cpu.abilist)
ZYG=$(g ro.zygote)
KERNEL=$(uname -r 2>/dev/null)
PATCH=$(g ro.build.version.security_patch)
FP=$(g ro.build.fingerprint)
MODVER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1)
[ -n "$MODVER" ] || MODVER="?"

# ---------- state ----------
TGT="$CONFIG_DIR/target.txt"
TGTN=0
[ -f "$TGT" ] && TGTN=$(grep -c . "$TGT" 2>/dev/null)
case "$TGTN" in ''|*[!0-9]*) TGTN=0 ;; esac
PKGN=0
[ -r /data/system/packages.list ] && PKGN=$(grep -c . /data/system/packages.list 2>/dev/null)
case "$PKGN" in ''|*[!0-9]*) PKGN=0 ;; esac

KSPID=$(pidof keystore2 2>/dev/null | awk '{print $1}')
[ -n "$KSPID" ] || KSPID=$(pidof keystore 2>/dev/null | awk '{print $1}')
KSINJ=no
[ -n "$KSPID" ] && grep -q 'libTEESimulator.so' "/proc/$KSPID/maps" 2>/dev/null && KSINJ=yes
ENGPID=$(pidof TEESimulator 2>/dev/null | awk '{print $1}')
[ -n "$ENGPID" ] || ENGPID=$(pidof supervisor 2>/dev/null | awk '{print $1}')

KBSZ=0
[ -f "$CONFIG_DIR/keybox.xml" ] && KBSZ=$(wc -c < "$CONFIG_DIR/keybox.xml" 2>/dev/null)
case "$KBSZ" in ''|*[!0-9]*) KBSZ=0 ;; esac
KBBAK=no
[ -s "$CONFIG_DIR/keybox.xml.bak" ] && KBBAK=yes

SELINUX=$(getenforce 2>/dev/null)
SSPID=$(pidof system_server 2>/dev/null | awk '{print $1}')

# ---------- self-check codes ----------
CODES=""
addcode() { case " $CODES " in *" $1 "*) ;; *) CODES="$CODES $1" ;; esac; }
[ "$TGTN" -lt 50 ] && addcode E_TGT
if [ "$KBSZ" -lt 200 ]; then addcode E_KB; fi
if [ -z "$KSPID" ]; then addcode E_KS; else
  [ "$KSINJ" = yes ] || addcode E_KS
fi
[ -z "$ENGPID" ] && addcode E_ENG
CODES=$(printf '%s' "$CODES" | sed 's/^ *//; s/ *$//')
[ -n "$CODES" ] || CODES="OK"
[ -n "$REASON" ] && CODES="$CODES ($REASON)"

# ---------- gates ----------
NOW=$(date +%s 2>/dev/null)
case "$NOW" in ''|*[!0-9]*) NOW=0 ;; esac
if [ "$MODE" != "force" ]; then
  LAST=$(cat "$LOGDIR/.last_auto" 2>/dev/null)
  case "$LAST" in ''|*[!0-9]*) LAST=0 ;; esac
  [ $((NOW - LAST)) -lt "$RATE" ] && exit 0
  LASTC=$(cat "$LOGDIR/.last_codes" 2>/dev/null)
  LASTCT=$(cat "$LOGDIR/.last_codes_time" 2>/dev/null)
  case "$LASTCT" in ''|*[!0-9]*) LASTCT=0 ;; esac
  if [ "$LASTC" = "$CODES" ] && [ $((NOW - LASTCT)) -lt "$SAME_RATE" ]; then
    exit 0
  fi
fi

STAMP=$(date +%Y%m%d_%H%M%S 2>/dev/null)
REP="$LOGDIR/report_${DEVID}_${STAMP}.txt"

{
  echo "===== FALCON INTEGRITY FIX - REPORT ====="
  echo "schema     : 4"
  echo "module     : $MODVER"
  echo "mode       : $MODE"
  echo "codes      : $CODES"
  echo "device_id  : $DEVID"
  echo "time       : $(date 2>/dev/null)"
  echo "uptime_s   : $(cut -d. -f1 /proc/uptime 2>/dev/null)"

  echo ""
  echo "===== DEVICE ====="
  echo "manufacturer : $MANUF"
  echo "model        : $MODEL"
  echo "device       : $DEVNAME"
  echo "android      : $ANDROID (sdk $SDK)"
  echo "abi          : $ABI"
  echo "abilist      : $ABIL"
  echo "zygote       : $ZYG"
  echo "kernel       : $KERNEL"
  echo "security_patch: $PATCH"
  echo "fingerprint  : $FP"

  echo ""
  echo "===== ENGINE ====="
  echo "engine_pid     : ${ENGPID:-DEAD}"
  echo "keystore2_pid  : ${KSPID:-DEAD}"
  echo "ks_injected    : $KSINJ"
  echo "system_server  : ${SSPID:-DEAD}"
  echo "selinux        : $SELINUX"
  echo "target_lines   : $TGTN"
  echo "packages_list  : $PKGN"
  echo "keybox_bytes   : $KBSZ"
  echo "keybox_bak     : $KBBAK"

  echo ""
  echo "===== TARGET CHECK ====="
  for p in com.google.android.gms com.google.android.gms.unstable com.android.vending com.google.android.gsf; do
    if grep -qE "^${p}[!?]?$" "$TGT" 2>/dev/null; then echo "have $p"; else echo "MISS $p"; fi
  done

  echo ""
  echo "===== ENGINE / KEYSTORE DETAIL (v2.5) ====="
  echo "--- process ages (a keystore daemon younger than the engine lost its injection)"
  ps -A -o PID,ELAPSED,NAME 2>/dev/null | grep -E 'keystore2|TEESimulator|supervisor|daemon' | head -12
  getprop 2>/dev/null | grep -E '^\[(init\.svc\.keystore2|ro\.hardware\.keystore[^]]*|ro\.boot\.vbmeta\.digest)\]'
  echo "--- keybox sanity (metadata only)"
  echo "looks-like: $(head -c 4096 "$CONFIG_DIR/keybox.xml" 2>/dev/null | grep -q Keybox && echo yes || echo NO)  certs: $(grep -o '<Certificate' "$CONFIG_DIR/keybox.xml" 2>/dev/null | wc -l | tr -d ' ')  privkeys: $(grep -o '<PrivateKey' "$CONFIG_DIR/keybox.xml" 2>/dev/null | wc -l | tr -d ' ')"
  echo "extra keyboxes: $(ls "$CONFIG_DIR"/*.xml 2>/dev/null | sed 's|.*/||' | grep -v '^keybox\.xml$' | tr '\n' ' ' | grep . || echo none)"
  echo "--- target shape"
  echo "forced(!): $(grep -c '!$' "$TGT" 2>/dev/null)  patch(?): $(grep -c '?$' "$TGT" 2>/dev/null)  sections: $(grep -c '^\[' "$TGT" 2>/dev/null)"
  echo "--- security patch"
  echo "security_patch.txt: $(cat "$CONFIG_DIR/security_patch.txt" 2>/dev/null | tr '\n' ' ')"
  getprop 2>/dev/null | grep -E '^\[(ro\.build\.version\.security_patch|ro\.vendor\.build\.security_patch|ro\.system\.build\.version\.security_patch)\]' | head -3
  echo "--- log tags"
  echo "ROOT3RB=$(getprop persist.log.tag.ROOT3RB 2>/dev/null) FALCON-TRICKY=$(getprop persist.log.tag.FALCON-TRICKY 2>/dev/null)"
  echo "--- SELinux denials around keystore / keybox (empty = good)"
  dmesg 2>/dev/null | grep -E 'avc: *denied' | grep -E 'keystore|falcon_tricky|store_falcon|adb_data_file|teesim' | tail -6

  echo ""
  echo "===== MODULES ====="
  ls /data/adb/modules 2>/dev/null

  echo ""
  echo "===== DAEMON LOG (tail 150) ====="
  tail -n 150 /data/adb/falcon_daemon.log 2>/dev/null

  echo ""
  echo "===== LOGCAT (filtered, tail 150) ====="
  logcat -d -t 400 2>/dev/null \
    | grep -iE 'TEESimulator|falcon|keystore2|keybox|attest|system_server|FATAL' \
    | tail -n 150

  echo ""
  echo "===== END ====="
} > "$REP" 2>/dev/null

# ---------- redaction ----------
for SECRET in "$(g ro.serialno)" "$(g ro.boot.serialno)" "$(g ro.boot.android_id)"; do
  [ -n "$SECRET" ] || continue
  [ "${#SECRET}" -ge 6 ] || continue
  sed -i "s|$SECRET|<redacted>|g" "$REP" 2>/dev/null
done
# keep the report small enough for a chat upload
REPLINES=$(grep -c . "$REP" 2>/dev/null)
case "$REPLINES" in ''|*[!0-9]*) REPLINES=0 ;; esac
if [ "$REPLINES" -gt 600 ]; then
  head -n 600 "$REP" > "$REP.tmp" 2>/dev/null && mv -f "$REP.tmp" "$REP" 2>/dev/null
fi
chmod 600 "$REP" 2>/dev/null

# ---------- delivery (direct to the maintainer via ntfy.sh) ----------
# The report is uploaded as a file attachment to a private random topic that
# only the maintainer's collector subscribes to. Nothing is posted to Telegram.
NTFY="https://ntfy.sh"

publish_report() {
  _f="$1"
  _title="$2"
  [ -s "$_f" ] || return 1
  command -v curl >/dev/null 2>&1 || return 1
  [ -n "$TOPIC" ] || return 1
  _name=$(basename "$_f" 2>/dev/null)
  _r=$(curl -s -m 90 -T "$_f" \
    -H "Filename: $_name" \
    -H "Title: $_title" \
    -H "Priority: 4" \
    -H "Tags: falcon,report" \
    "$NTFY/$TOPIC" 2>/dev/null)
  case "$_r" in
    *'"attachment"'*) return 0 ;;
    *) return 1 ;;
  esac
}

summary_report() {
  _f="$1"
  [ -s "$_f" ] || return 1
  command -v curl >/dev/null 2>&1 || return 1
  [ -n "$TOPIC" ] || return 1
  _s=$(sed -n '1,22p' "$_f" 2>/dev/null | head -c 3000)
  _r=$(curl -s -m 40 \
    -H "Title: FALCON $MODVER | $CODES | $MODEL" \
    -H "Priority: 4" \
    -H "Tags: falcon,summary" \
    --data-binary "$_s" \
    "$NTFY/$TOPIC" 2>/dev/null)
  case "$_r" in *'"id"'*) return 0 ;; *) return 1 ;; esac
}

if publish_report "$REP" "FALCON report $MODVER | $CODES | $MODEL"; then
  logmsg "sent $CODES"
  summary_report "$REP" || true
  # retry whatever is still queued (older reports, attachment only)
  for f in "$PEND"/*; do
    [ -f "$f" ] || continue
    publish_report "$f" "FALCON queued report | $MODEL" && rm -f "$f" 2>/dev/null
  done
else
  logmsg "send failed, queued locally"
  mv -f "$REP" "$PEND/" 2>/dev/null
  # keep only the 6 newest queued reports
  ls -1t "$PEND" 2>/dev/null | tail -n +7 | while read -r f; do
    rm -f "$PEND/$f" 2>/dev/null
  done
fi

# ---------- bookkeeping ----------
printf '%s\n' "$NOW" > "$LOGDIR/.last_auto" 2>/dev/null
printf '%s' "$CODES" > "$LOGDIR/.last_codes" 2>/dev/null
printf '%s\n' "$NOW" > "$LOGDIR/.last_codes_time" 2>/dev/null
# keep a small local archive (newest 10)
ls -1t "$LOGDIR"/report_*.txt 2>/dev/null | tail -n +11 | while read -r f; do
  rm -f "$f" 2>/dev/null
done
exit 0
