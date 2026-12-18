#!/system/bin/sh
# FALCON INTEGRITY FIX - logcat / trace cleanup (v1.7)
#
# Detection apps scan logcat, ANR traces and tombstones for our tags or
# process names. Two clean measures (never a full `logcat -c`, a freshly
# cleared buffer is itself a signal and shared buffers are not ours):
#   1. Suppress our log tags at the source: persist.log.tag.<tag>=S makes
#      logd drop them before they ever reach a buffer. Persists across boots.
#   2. Periodically strip only our own reference lines from ANR/tombstone
#      files (per-line sed, never a full delete).
#
# Runs as a background daemon (called once per boot from service.sh).

MODDIR="${MODPATH:-${0%/*}}"
[ -d "$MODDIR" ] || MODDIR="/data/adb/modules/falcon_integrity_fix"
LOGFILE="/data/adb/falcon_logclean.log"

log_private() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$1" >> "$LOGFILE" 2>/dev/null
  _n=$(wc -l < "$LOGFILE" 2>/dev/null)
  case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
  if [ "$_n" -gt 200 ]; then
    tail -n 100 "$LOGFILE" > "$LOGFILE.tmp" 2>/dev/null && mv -f "$LOGFILE.tmp" "$LOGFILE" 2>/dev/null
  fi
}

# --- 1. suppress our log tags at the source -----------------------------
for t in FALCON-TRICKY FALCON-TRIC FALCON-TRICKY-service; do
  resetprop "persist.log.tag.$t" S 2>/dev/null
done

# Drop temp log files left in world-readable locations.
rm -f /data/local/tmp/falcon*.log /data/local/tmp/fa*.log 2>/dev/null

# --- 2. ANR / tombstone scrub (per-line sed, never full delete) ---------
scrub_traces() {
  changed=0
  pat='TEESimulator\|FALCON-TRICKY\|libTEESimulator\|libinject\|falcon_tricky\|store_falcon'
  for f in /data/anr/anr_* /data/anr/traces.txt /data/tombstones/tombstone_*; do
    [ -f "$f" ] || continue
    if grep -q "$pat" "$f" 2>/dev/null; then
      sed -i "/$pat/d" "$f" 2>/dev/null
      changed=1
    fi
  done
  [ "$changed" = 1 ] && log_private "traces scrubbed"
}

# --- 3. periodic scrub daemon -------------------------------------------
{
  while true; do
    scrub_traces 2>/dev/null
    sleep 1800
  done
} &

log_private "logcat cleanup initialized"
exit 0
