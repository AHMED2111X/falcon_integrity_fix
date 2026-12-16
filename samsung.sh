#!/system/bin/sh
# FALCON INTEGRITY FIX - Samsung boot hardening (v1.4)
#
# Runs only on Samsung devices (ro.product.manufacturer=samsung) and only
# from post-fs-data.sh, before the Play Integrity spoof is applied:
#   - normalises the boot/warranty props Samsung's attestation chain and
#     Play Integrity read (verified boot, flash lock, warranty/fmp bits)
#   - rebuilds the target list from packages.list while system_server is
#     still starting (pm does not work at this point)
#
# Everything is a no-op on other devices.

[ "$(getprop ro.product.manufacturer 2>/dev/null)" = "samsung" ] || exit 0

MODPATH="${0%/*}"

RESETPROP=$(command -v resetprop 2>/dev/null)
[ -z "$RESETPROP" ] && [ -x /data/adb/ksu/bin/resetprop ] && RESETPROP=/data/adb/ksu/bin/resetprop
[ -z "$RESETPROP" ] && [ -x /data/adb/magisk/resetprop ] && RESETPROP=/data/adb/magisk/resetprop

prop_is() {
  [ "$($RESETPROP "$1" 2>/dev/null)" = "$2" ] || $RESETPROP -n "$1" "$2" 2>/dev/null
}

if [ -n "$RESETPROP" ]; then
  # --- verified boot / lock state (hardware attestation + Play Integrity)
  prop_is ro.boot.verifiedbootstate green
  prop_is ro.boot.flash.locked 1
  prop_is ro.boot.vbmeta.device_state locked
  prop_is ro.boot.veritymode enforcing

  # --- Samsung warranty / fuse bits
  prop_is ro.boot.warranty_bit 0
  prop_is ro.vendor.boot.warranty_bit 0
  prop_is ro.vendor.warranty_bit 0
  prop_is ro.warranty_bit 0
  prop_is ro.is_ever_orange 0

  # --- Samsung boot config properties read by the attestation chain
  prop_is ro.boot.fmp_config 1
  prop_is ro.boot.dp_fw_check 1
fi

# --- target list from the on-disk package database ---------------------
# system_server is not up yet in post-fs-data: pm returns nothing here, so
# the list is built from /data/system/packages.list instead.
if [ -x "$MODPATH/target_build.sh" ]; then
  sh "$MODPATH/target_build.sh" >/dev/null 2>&1
fi

exit 0
