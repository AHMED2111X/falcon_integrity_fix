#!/system/bin/sh
# FALCON INTEGRITY FIX - Magisk DenyList / Zygisk coexistence (v2.0)
# Ported from v3.49 post-fs-data.sh. When Zygisk is active, GMS and Vending
# must NOT be on Magisk's DenyList, otherwise Zygisk cannot inject the PIF
# module into them and Device Integrity drops to BASIC (common on Samsung
# Magisk setups where DenyList was populated by an older module). In
# script-only mode (no Zygisk) they are added instead.

command -v magisk >/dev/null 2>&1 || exit 0
magisk --denylist status >/dev/null 2>&1 || exit 0

ZYG_OK=0
for _zd in /data/adb/modules/zygisk_next /data/adb/modules/zygisksu \
           /data/adb/modules/neozygisk /data/adb/modules/rezygisk \
           /data/adb/modules/BreZygisk /data/adb/modules/brezygisk; do
  if [ -f "$_zd/module.prop" ] && [ ! -f "$_zd/disable" ]; then
    ZYG_OK=1
    break
  fi
done
[ "$ZYG_OK" = "0" ] && [ -S /dev/socket/zygisk ] && ZYG_OK=1
if [ "$ZYG_OK" = "0" ]; then
  case "$(magisk --sqlite "SELECT value FROM settings WHERE key='zygisk'" 2>/dev/null)" in
    *value=1*) ZYG_OK=1 ;;
  esac
fi

if [ "$ZYG_OK" = "1" ]; then
  magisk --denylist rm com.google.android.gms >/dev/null 2>&1
  magisk --denylist rm com.google.android.gms.unstable >/dev/null 2>&1
  magisk --denylist rm com.android.vending >/dev/null 2>&1
else
  magisk --denylist add com.google.android.gms >/dev/null 2>&1
  magisk --denylist add com.google.android.gms.unstable >/dev/null 2>&1
  magisk --denylist add com.android.vending >/dev/null 2>&1
fi
exit 0
