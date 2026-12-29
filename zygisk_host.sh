#!/system/bin/sh
# FALCON INTEGRITY FIX - Zygisk host probe + KernelSU UAPI check (v2.2)
#
# The Play Integrity half (zygisk/*.so) needs a Zygisk host. On KernelSU /
# KernelSU Next / APatch that host is an external module (Zygisk Next,
# ReZygisk, NeoZygisk ...). Zygisk Next 1.5.4 (2026-12-29) started to require
# KernelSU UAPI 7, while the latest KernelSU Next release (v3.4.2) reports
# UAPI 5 (UAPI 7 exists only in KernelSU Next master). Installing 1.5.4 on
# such a kernel therefore aborts with:
#     - KernelSU UAPI: unknown
#     ! KernelSU UAPI 7 or newer is required !
# and the last Zygisk Next that installs there is 1.5.3.
#
# This probe is used by the installer (customize.sh), the Action button and
# the user: it reports the active host and, when there is none, the exact
# version that matches the device instead of a generic "install Zygisk".
#
# Sourced:  zygisk_host / ksu_uapi / root_kind / zygisk_hint
# CLI:      sh zygisk_host.sh          -> host line (exit 0) or "none" (exit 1)
#           sh zygisk_host.sh hint     -> host line + the fix line
#
# FALCON_ADB_DIR is only a test hook (default /data/adb).

ZYG_IDS="zygisk_next zygisksu neozygisk rezygisk BreZygisk brezygisk nyazygisk yukizygisk nextzygisk"
FALCON_ADB="${FALCON_ADB_DIR:-/data/adb}"

# echoes "<name> [version]" of the active Zygisk host; returns 1 when none
zygisk_host() {
  for _zid in $ZYG_IDS; do
    _zd="$FALCON_ADB/modules/$_zid"
    [ -f "$_zd/module.prop" ] || continue
    [ -f "$_zd/disable" ] && continue
    [ -f "$_zd/remove" ] && continue
    _zn=$(sed -n 's/^name=//p' "$_zd/module.prop" 2>/dev/null | head -n 1 | tr -d '\r')
    _zv=$(sed -n 's/^version=//p' "$_zd/module.prop" 2>/dev/null | head -n 1 | tr -d '\r')
    [ -n "$_zn" ] || _zn="$_zid"
    if [ -n "$_zv" ]; then echo "$_zn $_zv"; else echo "$_zn"; fi
    return 0
  done
  for _zp in zygiskd neozygiskd rezygiskd brezygiskd nyazygiskd; do
    if pidof "$_zp" >/dev/null 2>&1; then echo "Zygisk ($_zp)"; return 0; fi
  done
  for _zs in /dev/socket/zygisk /dev/socket/zygiskd /dev/socket/rezygisk /dev/socket/rezygiskd /dev/socket/neozygiskd; do
    if [ -S "$_zs" ]; then echo "Zygisk (${_zs##*/})"; return 0; fi
  done
  if command -v magisk >/dev/null 2>&1; then
    case "$(magisk --sqlite "SELECT value FROM settings WHERE key='zygisk'" 2>/dev/null)" in
      *value=1*) echo "Magisk built-in Zygisk"; return 0 ;;
    esac
  fi
  return 1
}

# KernelSU / KernelSU Next UAPI version: installer env first, then ksud
ksu_uapi() {
  _ku="${KSU_UAPI_VER:-}"
  if [ -n "$_ku" ]; then echo "$_ku"; return 0; fi
  for _kk in "$FALCON_ADB/ksud" "$FALCON_ADB/ksu/bin/ksud"; do
    [ -x "$_kk" ] || continue
    _ku=$("$_kk" --version 2>/dev/null | sed -n 's/.*uapi: *\([0-9][0-9]*\).*/\1/p' | head -n 1)
    if [ -n "$_ku" ]; then echo "$_ku"; return 0; fi
  done
  echo unknown
}

# magisk | kernelsu | apatch | unknown
root_kind() {
  if [ -n "$APATCH" ] || [ -d "$FALCON_ADB/ap" ]; then echo apatch; return 0; fi
  if [ -n "$KSU" ] || [ -d "$FALCON_ADB/ksu" ] || [ -f "$FALCON_ADB/ksud" ]; then echo kernelsu; return 0; fi
  if [ -n "$MAGISK_VER_CODE" ] || [ -d "$FALCON_ADB/magisk" ]; then echo magisk; return 0; fi
  echo unknown
}

# one line telling the user what to install when no host is active
zygisk_hint() {
  case "$(root_kind)" in
    kernelsu)
      _uk=$(ksu_uapi)
      case "$_uk" in
        ''|*[!0-9]*)
          echo "Zygisk Next 1.5.4 needs KernelSU UAPI 7 (KernelSU Next master); if it stops at 'UAPI: unknown', install Zygisk Next 1.5.3" ;;
        7|[89]|[1-9][0-9]*)
          echo "install Zygisk Next (latest) or ReZygisk, then reboot" ;;
        *)
          echo "KernelSU UAPI $_uk < 7: Zygisk Next 1.5.4 aborts - install Zygisk Next 1.5.3 (or ReZygisk), then reboot" ;;
      esac ;;
    apatch)
      echo "install Zygisk Next 1.5.3+ (or ReZygisk) from the APatch app, then reboot" ;;
    magisk)
      echo "enable Magisk built-in Zygisk (Settings) or install Zygisk Next 1.5.3+ with built-in Zygisk off" ;;
    *)
      echo "install Zygisk Next 1.5.3 (Zygisk Next 1.5.4 needs KernelSU UAPI 7) or ReZygisk, then reboot" ;;
  esac
}

# CLI mode only when executed directly, never when sourced by the installer
case "${0##*/}" in
  zygisk_host.sh)
    if _zh=$(zygisk_host); then
      echo "$_zh"
      exit 0
    fi
    echo "none"
    [ "$1" = "hint" ] && zygisk_hint
    exit 1
    ;;
esac
