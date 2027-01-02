#!/system/bin/sh
# FALCON INTEGRITY FIX removal.

# (v2.5) remove the Magisk DenyList entries this module added (the exact 12
# pairs from denylist.sh - entries only, never the user's own entries and never
# the "Enforce DenyList" toggle).
if command -v magisk >/dev/null 2>&1 && magisk --denylist ls >/dev/null 2>&1; then
  magisk --denylist rm com.google.android.gms com.google.android.gms >/dev/null 2>&1
  magisk --denylist rm com.google.android.gms com.google.android.gms.unstable >/dev/null 2>&1
  magisk --denylist rm com.google.android.gms com.google.android.gms.persistent >/dev/null 2>&1
  magisk --denylist rm com.google.android.gms com.google.android.gms.ui >/dev/null 2>&1
  magisk --denylist rm com.google.android.gms com.google.android.gms:snet >/dev/null 2>&1
  magisk --denylist rm com.google.android.gsf com.google.android.gsf >/dev/null 2>&1
  magisk --denylist rm com.android.vending com.android.vending >/dev/null 2>&1
  magisk --denylist rm com.android.vending com.android.vending:background >/dev/null 2>&1
  magisk --denylist rm com.google.android.gm com.google.android.gm >/dev/null 2>&1
  magisk --denylist rm com.anu.developers3k.rootchecker com.anu.developers3k.rootchecker >/dev/null 2>&1
  magisk --denylist rm gr.nikolasspyr.integritycheck gr.nikolasspyr.integritycheck >/dev/null 2>&1
  magisk --denylist rm io.github.vvb2060.keyattestation io.github.vvb2060.keyattestation >/dev/null 2>&1
fi

# (v2.5) revert the ROM-spoof props rom_spoof_block.sh wrote - only when the
# prop still holds exactly the value we set (never clobber a ROM's own value).
if command -v resetprop >/dev/null 2>&1; then
  _rv() { [ "$(resetprop "$1" 2>/dev/null)" = "$2" ] && resetprop -p --delete "$1" 2>/dev/null; }
  _rv persist.sys.pihooks.disable.gms_props                 true
  _rv persist.sys.pihooks.disable.gms_key_attestation_block true
  _rv persist.sys.entryhooks_enabled                        false
  _rv persist.sys.spoof.gms                                 false
  _rv persist.sys.pixelprops.gms                            false
  _rv persist.sys.pixelprops.gapps                          false
  _rv persist.sys.pixelprops.google                         false
  _rv persist.sys.pixelprops.pi                             false
  _rv persist.sys.pp.gms                                    false
  _rv persist.sys.pp.finsky                                 false
  _rv persist.sys.pihooks.first_api_level                   ""
  _rv persist.sys.pihooks.security_patch                    ""
  rm -f /data/adb/pif.prop 2>/dev/null
fi

# The PIF mirror is ours only when it carries no module.prop: a real
# TrickyStore module at that path must stay.
if [ -d /data/adb/modules/tricky_store ] && [ ! -f /data/adb/modules/tricky_store/module.prop ]; then
  rm -rf /data/adb/modules/tricky_store
fi

# Double link: removing this module removes FALCON TRICKY too (the reverse
# lives in falcon_tricky/uninstall.sh). The env guard stops the recursion: the
# companion script is told the removal started here.
if [ "${FALCON_FROM_COMPANION:-0}" != "1" ]; then
  for B in /data/adb/modules /data/adb/modules_update; do
    [ -d "$B/falcon_tricky" ] || continue
    if [ -f "$B/falcon_tricky/uninstall.sh" ]; then
      FALCON_FROM_MAIN=1 sh "$B/falcon_tricky/uninstall.sh" >/dev/null 2>&1 || true
    fi
    rm -rf "$B/falcon_tricky" 2>/dev/null
  done
fi
