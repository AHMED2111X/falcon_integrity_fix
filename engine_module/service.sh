#!/system/bin/sh
# FALCON TRICKY - TEE attestation engine service.
# Keeps the attestation engine alive: fast watchdog, memory-pressure
# protection and a keystore2 injection check.
MODDIR="${0%/*}"
. "$MODDIR/attest.sh"

# TEESimulator-RS needs a fully booted system: starting before
# sys.boot_completed misses the keystore2 injection window and the
# daemon crash-loops with EBADF.
until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done

# Right after an install the engine files may still be deploying.
_i=0
while [ ! -x "$MODDIR/supervisor" ] && [ "$_i" -lt 30 ]; do sleep 2; _i=$((_i + 1)); done

harden_procs() {
  for proc in TEESimulator supervisor daemon; do
    for pid in $(pidof "$proc" 2>/dev/null); do
      echo -1000 > "/proc/$pid/oom_score_adj" 2>/dev/null
      renice -n -5 -p "$pid" >/dev/null 2>&1
    done
  done
}

engine_start() {
  # Never run two attestation engines at once: clear leftovers first.
  for proc in TEESimulator supervisor daemon; do
    for pid in $(pidof "$proc" 2>/dev/null); do kill -9 "$pid" 2>/dev/null; done
  done
  pkill -9 -f TEESimulator 2>/dev/null
  attest_start
  sleep 2
  harden_procs
}

injected() {
  _ks=$(pidof keystore2 2>/dev/null)
  [ -n "$_ks" ] || return 1
  grep -q 'libTEESimulator.so' "/proc/$_ks/maps" 2>/dev/null
}

engine_start

# Append the restart reason and the recent engine logcat to the daemon log,
# so a report from a device without adb contains the crash reason.
crash_dump() {
  _log=/data/adb/falcon_daemon.log
  {
    printf '\n[%s] RESTART: %s\n' "$(date 2>/dev/null)" "$1"
    logcat -d -t 800 2>/dev/null | grep -iE 'TEESimulator|DEBUG|libc|android_runtime|keystore2|falcon_tricky|linker' | tail -60
  } >> "$_log" 2>/dev/null
  _lines=$(wc -l < "$_log" 2>/dev/null)
  case "$_lines" in ''|*[!0-9]*) _lines=0 ;; esac
  if [ "$_lines" -gt 800 ]; then
    tail -n 400 "$_log" > "$_log.tmp" 2>/dev/null && mv -f "$_log.tmp" "$_log" 2>/dev/null
  fi
}

# Watchdog: every 15 s make sure the daemon is alive and still injected
# into keystore2. A dead daemon is restarted at once; a lost injection only
# after four consecutive misses (a full minute) so a slow first injection
# never kills a healthy engine.
DEATHS=0
INJ_MISS=0
while true; do
  sleep 15
  if ! attest_alive 2>/dev/null; then
    DEATHS=$((DEATHS + 1))
    log -t FALCON-TRICKY "attestation engine died (x$DEATHS) - restarting"
    crash_dump "engine died (x$DEATHS)"
    engine_start
    INJ_MISS=0
    continue
  fi
  DEATHS=0
  harden_procs
  if injected; then
    INJ_MISS=0
  else
    INJ_MISS=$((INJ_MISS + 1))
    if [ "$INJ_MISS" -ge 4 ]; then
      log -t FALCON-TRICKY "keystore2 injection lost for ${INJ_MISS} checks - restarting engine"
      crash_dump "keystore2 injection lost (x$INJ_MISS)"
      engine_start
      INJ_MISS=0
    fi
  fi
done &

# Keep the manager description live (same format as the old FALCON TRICKY):
# engine state | Google protection X/3 | keybox status with expiry.
{
  sleep 20
  while true; do
    TARGET_TXT=/data/adb/store_falcon/target.txt
    if attest_alive 2>/dev/null; then ENGINE_TAG="⚙️ Engine: Running"; else ENGINE_TAG="⚙️ Engine: Stopped"; fi
    GOOGLE_PROT=0
    for _pkg in com.google.android.gms com.google.android.gms.unstable com.android.vending; do
      grep -qE "^${_pkg}!?$" "$TARGET_TXT" 2>/dev/null && GOOGLE_PROT=$((GOOGLE_PROT + 1))
    done
    _kbe=$(tail -n 1 "$MODDIR/kb_expiry.txt" 2>/dev/null | tr -d ' \t\r\n')
    case "$_kbe" in ''|unknown|UNKNOWN) __KE="" ;; *) __KE=" (exp: $_kbe)" ;; esac
    if [ -s /data/adb/store_falcon/keybox.xml ]; then
      _kbst=$(head -n 1 /data/adb/falcon_keysync/kb_state 2>/dev/null | cut -d' ' -f1)
      case "$_kbst" in
        REVOKED*) KB_TAG="🔑 REVOKED${__KE}" ;;
        *)        KB_TAG="🔑 OK${__KE}" ;;
      esac
    else
      KB_TAG="🔑 Missing"
    fi
    sed -i "s|^description=.*|description=$ENGINE_TAG \| Google: $GOOGLE_PROT/3 \| $KB_TAG|" "$MODDIR/module.prop" 2>/dev/null
    sleep 20
  done
} &
