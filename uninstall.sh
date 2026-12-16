#!/system/bin/sh
# FALCON INTEGRITY FIX removal.

# The PIF mirror is ours only when it carries no module.prop: a real
# TrickyStore module at that path must stay.
if [ -d /data/adb/modules/tricky_store ] && [ ! -f /data/adb/modules/tricky_store/module.prop ]; then
  rm -rf /data/adb/modules/tricky_store
fi

# Double link: removing this module removes FALCON TRICKY too (the reverse
# lives in falcon_tricky/uninstall.sh). The env guard stops the recursion:
# the companion script is told the removal started here.
if [ "${FALCON_FROM_COMPANION:-0}" != "1" ]; then
  for B in /data/adb/modules /data/adb/modules_update; do
    [ -d "$B/falcon_tricky" ] || continue
    if [ -f "$B/falcon_tricky/uninstall.sh" ]; then
      FALCON_FROM_MAIN=1 sh "$B/falcon_tricky/uninstall.sh" >/dev/null 2>&1 || true
    fi
    rm -rf "$B/falcon_tricky" 2>/dev/null
  done
fi
