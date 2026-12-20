#!/system/bin/sh
# FALCON TRICKY - TEE attestation engine service.
# Keeps the attestation engine alive: 120 s watchdog, memory-pressure
# protection and a keystore2 injection check.
MODDIR="${0%/*}"
[ -d "$MODDIR" ] || MODDIR="/data/adb/modules/falcon_tricky"
cd "$MODDIR" 2>/dev/null || true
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

# The injection target differs by Android generation: keystore2 on Android 12+
# (SDK 31+) and the legacy `keystore` daemon on Android 10/11 (the engine's
# KeystoreInterceptor targets `keystore` there). Checking only keystore2 made
# the watchdog believe a healthy Android 10/11 engine was un-injected, so it
# restarted it forever and the keybox was never used.
ks_target() {
  _p=$(pidof keystore2 2>/dev/null | awk '{print $1}')
  [ -n "$_p" ] || _p=$(pidof keystore 2>/dev/null | awk '{print $1}')
  printf '%s' "$_p"
}

injected() {
  _ks=$(ks_target)
  [ -n "$_ks" ] || return 1
  grep -q 'libTEESimulator.so' "/proc/$_ks/maps" 2>/dev/null
}

# Full recovery: the injection lives inside the keystore daemon's memory, so
# it can only come back when that daemon starts fresh. Restores the keybox
# from the backup when needed, rebuilds an empty target list, restarts the
# daemon (keystore2, or legacy keystore on Android 10/11), then relaunches the
# engine so it injects into the new process.
revive() {
  _cfg=/data/adb/store_falcon
  _main=/data/adb/modules/falcon_integrity_fix

  if [ ! -s "$_cfg/keybox.xml" ] && [ -s "$_cfg/keybox.xml.bak" ]; then
    cp -f "$_cfg/keybox.xml.bak" "$_cfg/keybox.xml" 2>/dev/null
    chmod 600 "$_cfg/keybox.xml" 2>/dev/null
  elif [ -s "$_cfg/keybox.xml" ] && [ ! -s "$_cfg/keybox.xml.bak" ]; then
    cp -f "$_cfg/keybox.xml" "$_cfg/keybox.xml.bak" 2>/dev/null
    chmod 600 "$_cfg/keybox.xml.bak" 2>/dev/null
  fi

  _tn=$(grep -c . "$_cfg/target.txt" 2>/dev/null)
  case "$_tn" in ''|*[!0-9]*) _tn=0 ;; esac
  if [ "$_tn" -lt 50 ] && [ -f "$_main/target_build.sh" ]; then
    sh "$_main/target_build.sh" >/dev/null 2>&1
  fi

  for proc in TEESimulator supervisor daemon; do
    for pid in $(pidof "$proc" 2>/dev/null); do kill -9 "$pid" 2>/dev/null; done
  done
  pkill -9 -f TEESimulator 2>/dev/null

  _ks=$(pidof keystore2 2>/dev/null)
  [ -n "$_ks" ] || _ks=$(pidof keystore 2>/dev/null)
  for pid in $_ks; do kill -9 "$pid" 2>/dev/null; done
  _i=0
  while [ "$_i" -lt 15 ]; do
    [ -n "$(pidof keystore2 2>/dev/null)" ] && break
    [ -n "$(pidof keystore 2>/dev/null)" ] && break
    sleep 1
    _i=$((_i + 1))
  done
  sleep 2

  attest_start
  sleep 3
  harden_procs
  for _p in $(pidof keystore2 2>/dev/null) $(pidof keystore 2>/dev/null); do
    echo -1000 > "/proc/$_p/oom_score_adj" 2>/dev/null
  done

  date +%s > "$_cfg/.last_revive" 2>/dev/null
  if injected; then
    log -t FALCON-TRICKY "revive ok: keystore restarted and engine re-injected"
  else
    log -t FALCON-TRICKY "revive done: injection not visible yet"
  fi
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

# Watchdog (v1.7 / v1.8): every 120 s make sure the daemon is alive and still
# injected into the keystore daemon (keystore2 on Android 12+, legacy
# `keystore` on Android 10/11 — see ks_target()).
#   - dead daemon  -> attest_start only: the keystore daemon is NOT killed (the
#     old 15 s kill-keystore2 loop was itself an E_KS source on slow devices
#     and wiped every app's unlocked keys).
#   - injection lost while the engine lives -> restart the engine once to
#     re-inject into the running daemon; only if that still fails, fall back
#     to the full revive() (which restarts the daemon).
# Crash-loop guards back off up to 10 min so a broken engine cannot spin.
REPORT_BIN=/data/adb/modules/falcon_integrity_fix/logcollect.sh
report_async() {
  [ -f "$REPORT_BIN" ] || return 0
  ( sh "$REPORT_BIN" auto "$1" >/dev/null 2>&1 & )
}

DEATHS=0
INJ_MISS=0
INJ_FAILS=0
while true; do
  sleep 120
  if ! attest_alive 2>/dev/null; then
    DEATHS=$((DEATHS + 1))
    log -t FALCON-TRICKY "attestation engine died (x$DEATHS) - restarting engine"
    crash_dump "engine died (x$DEATHS)"
    engine_start
    report_async E_ENG
    INJ_MISS=0
    if [ "$DEATHS" -ge 2 ]; then
      _nap=$((DEATHS * 60))
      [ "$_nap" -gt 600 ] && _nap=600
      log -t FALCON-TRICKY "engine died x$DEATHS in a row - cooling ${_nap}s"
      sleep "$_nap"
    fi
    continue
  fi
  DEATHS=0
  harden_procs
  if injected; then
    INJ_MISS=0
    INJ_FAILS=0
  else
    INJ_MISS=$((INJ_MISS + 1))
    log -t FALCON-TRICKY "keystore injection missing (check $INJ_MISS)"
    if [ "$INJ_MISS" -eq 2 ]; then
      # Engine alive but not in the keystore daemon: restart the engine so it
      # re-injects; the daemon itself is left running.
      log -t FALCON-TRICKY "injection still missing - restarting engine only"
      engine_start
    elif [ "$INJ_MISS" -ge 3 ]; then
      # Critical: injection did not come back after an engine restart.
      INJ_FAILS=$((INJ_FAILS + 1))
      log -t FALCON-TRICKY "injection lost after engine restart - full revive (x$INJ_FAILS)"
      crash_dump "keystore injection lost (full revive x$INJ_FAILS)"
      revive
      report_async E_KS
      INJ_MISS=0
      if [ "$INJ_FAILS" -ge 2 ]; then
        _nap=$((INJ_FAILS * 120))
        [ "$_nap" -gt 600 ] && _nap=600
        log -t FALCON-TRICKY "injection lost x$INJ_FAILS in a row - cooling ${_nap}s"
        sleep "$_nap"
      fi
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
    # --- self-check: the conditions that silently break attestation
    # E_TGT empty/missing target list, E_KB keybox missing/truncated,
    # E_KS keystore daemon (keystore2, or keystore on Android 10/11) not
    # running or not injected with libTEESimulator.
    CODES=""
    _tn=$(grep -c . "$TARGET_TXT" 2>/dev/null)
    case "$_tn" in ''|*[!0-9]*) _tn=0 ;; esac
    [ "$_tn" -lt 50 ] && CODES="$CODES E_TGT"
    _kbsz=$(wc -c < /data/adb/store_falcon/keybox.xml 2>/dev/null)
    case "$_kbsz" in ''|*[!0-9]*) _kbsz=0 ;; esac
    [ "$_kbsz" -lt 200 ] && CODES="$CODES E_KB"
    _ksp=$(ks_target)
    if [ -z "$_ksp" ] || ! grep -q 'libTEESimulator.so' "/proc/$_ksp/maps" 2>/dev/null; then
      CODES="$CODES E_KS"
    fi
    CODES=$(printf '%s' "$CODES" | sed 's/^ *//; s/ *$//')
    if [ -z "$CODES" ]; then
      CODES="OK"
    else
      report_async "$CODES"
    fi
    sed -i "s|^description=.*|description=$ENGINE_TAG \| Google: $GOOGLE_PROT/3 \| $KB_TAG\| selfcheck: $CODES|" "$MODDIR/module.prop" 2>/dev/null
    sleep 20
  done
} &
