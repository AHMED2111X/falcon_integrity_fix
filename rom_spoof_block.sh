#!/system/bin/sh
# FALCON INTEGRITY FIX - block ROM-level Play Integrity spoof engines (v2.5)
#
# Custom ROMs (LineageOS, EvolutionX, PixelOS, ...) ship their own pixel-prop /
# pihook / entryhook spoofers that fight FALCON's PIF half: they re-set Build.*
# every boot and leak extra hooks that STRONG checks flag. This script disables
# them so FALCON is the single source of truth for the spoofed fingerprint.
#
# Runs from post-fs-data.sh (before GMS starts). Only acts when a ROM spoof
# engine is actually present (prop names below or gms_certified_props.json).
# Opt out: create /data/adb/falcon/rom_spoof_block_off (any content).
# uninstall.sh reverts every value written here, but only when the prop still
# holds exactly that value.

[ -f /data/adb/falcon/rom_spoof_block_off ] && exit 0

RESETPROP=$(command -v resetprop 2>/dev/null)
[ -z "$RESETPROP" ] && [ -x /data/adb/ksu/bin/resetprop ] && RESETPROP=/data/adb/ksu/bin/resetprop
[ -z "$RESETPROP" ] && [ -x /data/adb/magisk/resetprop ] && RESETPROP=/data/adb/magisk/resetprop
[ -n "$RESETPROP" ] || exit 0

GMS_PROPS_FILE="/data/system/gms_certified_props.json"

gate=0
$RESETPROP 2>/dev/null | grep -qE 'persist\.sys\.(pihooks|entryhooks|spoof|pixelprops|pp)' && gate=1
[ -n "$(getprop ro.aospa.version 2>/dev/null)" ] && gate=1
[ -n "$(getprop net.pixelos.version 2>/dev/null)" ] && gate=1
[ -n "$(getprop ro.afterlife.version 2>/dev/null)" ] && gate=1
[ -f "$GMS_PROPS_FILE" ] && gate=1
[ "$gate" = "0" ] && exit 0

set_persist() {
    $RESETPROP -n -p "$1" "$2" 2>/dev/null
}

# Seed empty values for the hooks that PihookGMS / EntryHooks read at startup,
# so the engine sees the slot already occupied and bails instead of writing
# its own. Skipped when the ROM already has a value.
for hook in persist.sys.pihooks.first_api_level persist.sys.pihooks.security_patch; do
    $RESETPROP 2>/dev/null | grep -q "$hook" || set_persist "$hook" ""
done

# Hard-disable the known ROM spoof toggles.
set_persist persist.sys.pihooks.disable.gms_props                 true
set_persist persist.sys.pihooks.disable.gms_key_attestation_block true
set_persist persist.sys.entryhooks_enabled                        false
set_persist persist.sys.spoof.gms                                 false
set_persist persist.sys.pixelprops.gms                            false
set_persist persist.sys.pixelprops.gapps                          false
set_persist persist.sys.pixelprops.google                         false
set_persist persist.sys.pixelprops.pi                             false
set_persist persist.sys.pp.gms                                    false
set_persist persist.sys.pp.finsky                                 false

# Wipe leftover pihook / pixelprops props we did not handle explicitly so the
# property table carries no identifiable spoof-engine markers.
$RESETPROP 2>/dev/null | grep -E '(pihook|pixelprops)' | sed 's/^\[\(.*\)\]:.*/\1/' | \
while IFS= read -r prop; do
    [ -z "$prop" ] && continue
    $RESETPROP -p --delete "$prop" 2>/dev/null || true
done

exit 0
