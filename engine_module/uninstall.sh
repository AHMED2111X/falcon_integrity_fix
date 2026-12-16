#!/system/bin/sh
# FALCON TRICKY - stop the TEE daemon. keybox.xml / target.txt in
# /data/adb/store_falcon belong to the user and are kept.
for proc in TEESimulator supervisor daemon; do
  for pid in $(pidof "$proc" 2>/dev/null); do kill -9 "$pid" 2>/dev/null; done
done
pkill -9 -f TEESimulator 2>/dev/null

# Double link: removing FALCON TRICKY removes FALCON INTEGRITY FIX too (the
# reverse lives in the main module's uninstall.sh). The env guard stops the
# recursion: the main script is told the removal started here.
if [ "${FALCON_FROM_MAIN:-0}" != "1" ]; then
  for B in /data/adb/modules /data/adb/modules_update; do
    [ -d "$B/falcon_integrity_fix" ] || continue
    if [ -f "$B/falcon_integrity_fix/uninstall.sh" ]; then
      FALCON_FROM_COMPANION=1 sh "$B/falcon_integrity_fix/uninstall.sh" >/dev/null 2>&1 || true
    fi
    rm -rf "$B/falcon_integrity_fix" 2>/dev/null
  done
fi
