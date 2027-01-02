#!/system/bin/sh
# FALCON INTEGRITY FIX - late-boot bootloader / OEM prop hardening (v2.0)
# Ported from v3.49 (the Samsung-tested release). Runs after sys.boot_completed
# because some OEM ROMs (Samsung OneUI / Knox, Realme, OnePlus) rewrite the
# warranty and verified-boot properties AFTER post-fs-data.sh, which made
# SafetyNet / Play Integrity fail even though the early props were correct.
#
# Everything writes through resetprop (memory only) and only when different.

MODDIR="${0%/*}"
[ -d "$MODDIR" ] || MODDIR="/data/adb/modules/falcon_integrity_fix"

RESETPROP=$(command -v resetprop 2>/dev/null)
[ -z "$RESETPROP" ] && [ -x /data/adb/ksu/bin/resetprop ] && RESETPROP=/data/adb/ksu/bin/resetprop
[ -z "$RESETPROP" ] && [ -x /data/adb/magisk/resetprop ] && RESETPROP=/data/adb/magisk/resetprop
[ -n "$RESETPROP" ] || exit 0

set_prop_if_diff() {
  _cur=$($RESETPROP "$1" 2>/dev/null)
  if [ -n "$_cur" ] && [ "$_cur" != "$2" ]; then
    $RESETPROP -n "$1" "$2" 2>/dev/null
  fi
}
set_prop_if_match() {
  [ "$($RESETPROP "$1" 2>/dev/null)" = "$2" ] && $RESETPROP -n "$1" "$3" 2>/dev/null
  return 0
}
del_prop() {
  $RESETPROP "$1" >/dev/null 2>&1 && $RESETPROP --delete "$1" 2>/dev/null
  return 0
}

# --- 1) Bootloader / verified boot (all OEMs; ro.secureboot.lockstate is
#        the Samsung-specific flag v3.49 set) ------------------------------
set_prop_if_diff ro.secureboot.lockstate locked
set_prop_if_diff ro.boot.flash.locked 1
set_prop_if_diff ro.boot.realme.lockstate 1
set_prop_if_diff ro.boot.realmebootstate green
set_prop_if_diff ro.boot.vbmeta.device_state locked
set_prop_if_diff vendor.boot.vbmeta.device_state locked
set_prop_if_diff vendor.boot.verifiedbootstate green
set_prop_if_diff ro.boot.verifiedbootstate green
set_prop_if_diff ro.boot.veritymode enforcing
set_prop_if_diff vendor.boot.veritymode enforcing
set_prop_if_diff ro.boot.veritymode.managed yes
set_prop_if_diff ro.boot.vbmeta.invalidate_on_error yes
set_prop_if_diff sys.oem_unlock_allowed 0
set_prop_if_diff service.adb.root 0
set_prop_if_diff ro.boot.selinux enforcing

# --- 2) Samsung Knox / warranty fuse bits (re-applied late!) -------------
set_prop_if_diff ro.boot.warranty_bit 0
set_prop_if_diff ro.vendor.boot.warranty_bit 0
set_prop_if_diff ro.vendor.warranty_bit 0
set_prop_if_diff ro.warranty_bit 0
set_prop_if_diff ro.boot.fmp_config 1
set_prop_if_diff ro.boot.dp_fw_check 1
set_prop_if_diff ro.is_ever_orange 0

# --- 3) Recovery / debug / custom-ROM markers ---------------------------
set_prop_if_match ro.boot.mode recovery unknown
set_prop_if_match ro.bootmode recovery unknown
set_prop_if_match vendor.boot.mode recovery unknown
set_prop_if_match ro.boot.bootmode recovery unknown
set_prop_if_match vendor.boot.bootmode recovery unknown
del_prop ro.build.selinux
del_prop ro.boot.verifiedbooterror
del_prop ro.boot.verifyerrorpart
del_prop persist.sys.pihooks.first_api_level
for _lp in ro.lineage.build.version ro.lineage.version ro.lineage.display.version ro.modversion ro.cm.version; do
  del_prop "$_lp"
done

# --- 4) Sync the security patch with the active PIF fingerprint ---------
# (v2.4) One source of truth: the SECURITY_PATCH= of the active PIF prop.
# It is written to:
#   - /data/adb/store_falcon/security_patch.txt (the engine's config root)
#     as system= / vendor= / boot= so the keystore attestation stamps exactly
#     this date (the engine reloads the file when it changes),
#   - the *.security_patch= wildcard line of the PIF prop files,
#   - ro.build.version.security_patch, ro.vendor.build.security_patch and
#     ro.system.build.version.security_patch (set verbatim, never raised).
_novo_patch=""
for _pf in "$MODDIR/custom.pif.prop" "$MODDIR/pif.prop" \
           /data/adb/modules/falcon_tricky/custom.pif.prop /data/adb/modules/falcon_tricky/pif.prop; do
  [ -s "$_pf" ] || continue
  _novo_patch=$(awk -F= '/^SECURITY_PATCH=/{print $2; exit}' "$_pf" 2>/dev/null | tr -d '\r "')
  case "$_novo_patch" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) break ;;
    *) _novo_patch="" ;;
  esac
done
if [ -n "$_novo_patch" ]; then
  _cfg=/data/adb/store_falcon
  mkdir -p "$_cfg" 2>/dev/null
  chmod 755 "$_cfg" 2>/dev/null
  # (v2.5) optional per-partition overrides: /data/adb/store_falcon/patch.conf
  #   system=YYYY-MM-DD
  #   vendor=YYYY-MM-DD
  #   boot=YYYY-MM-DD
  # any line left out keeps the fingerprint's own SECURITY_PATCH; a missing or
  # invalid file = all three take the fingerprint date (the old behaviour).
  _p_sys="$_novo_patch"; _p_ven="$_novo_patch"; _p_boot="$_novo_patch"
  if [ -s "$_cfg/patch.conf" ]; then
    while IFS='=' read -r _pk _pv; do
      _pk=$(printf '%s' "$_pk" | tr -d ' \t\r')
      _pv=$(printf '%s' "$_pv" | tr -d ' \t\r')
      case "$_pk" in system|vendor|boot) ;; *) continue ;; esac
      case "$_pv" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) continue ;; esac
      _pm=${_pv#????-}; _pm=${_pm%-*}; _pd=${_pv##*-}
      case "$_pm" in 01|02|03|04|05|06|07|08|09|10|11|12) ;; *) continue ;; esac
      case "$_pd" in 0[1-9]|1[0-9]|2[0-9]|3[01]) ;; *) continue ;; esac
      case "$_pk" in
        system) _p_sys="$_pv" ;;
        vendor) _p_ven="$_pv" ;;
        boot)   _p_boot="$_pv" ;;
      esac
    done < "$_cfg/patch.conf"
  fi
  printf 'system=%s\nvendor=%s\nboot=%s\n' "$_p_sys" "$_p_ven" "$_p_boot" \
    > "$_cfg/security_patch.txt" 2>/dev/null
  chmod 644 "$_cfg/security_patch.txt" 2>/dev/null
  chown 0:0 "$_cfg/security_patch.txt" 2>/dev/null
  # wildcard prop the PIF hook reports to every app
  for _pf in "$MODDIR/custom.pif.prop" /data/adb/modules/falcon_tricky/custom.pif.prop; do
    [ -f "$_pf" ] || continue
    if grep -qE '^#?\*\.security_patch=' "$_pf" 2>/dev/null; then
      sed -i "s|^[#]\?\*\.security_patch=.*|*.security_patch=$_p_sys|" "$_pf" 2>/dev/null
    else
      printf '*.security_patch=%s\n' "$_p_sys" >> "$_pf" 2>/dev/null
    fi
  done
  set_prop_if_diff ro.build.version.security_patch "$_p_sys"
  set_prop_if_diff ro.vendor.build.security_patch "$_p_ven"
  set_prop_if_diff ro.system.build.version.security_patch "$_p_sys"
fi

# --- 5) Compact the property space (drop stale overwritten values) ------
if command -v timeout >/dev/null 2>&1; then
  timeout 10 $RESETPROP --compact >/dev/null 2>&1 || true
else
  $RESETPROP --compact >/dev/null 2>&1 || true
fi

# --- 6) Live SELinux policy on Magisk (v3.49 Samsung fix) ---------------
if [ -f "$MODDIR/sepolicy.rule" ] && command -v magisk >/dev/null 2>&1; then
  magisk policy --live --file "$MODDIR/sepolicy.rule" >/dev/null 2>&1 || true
fi
for _ctx in "$MODDIR/sepolicy.rule" /data/adb/store_falcon/keybox.xml /data/adb/store_falcon/target.txt /data/adb/store_falcon/boot_hash.bin; do
  [ -f "$_ctx" ] && chcon u:object_r:system_file:s0 "$_ctx" 2>/dev/null
done

exit 0
