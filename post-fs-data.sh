#!/system/bin/sh
MODPATH="${0%/*}"

# --- (v2.0) Samsung-tested live SELinux policy (from v3.49) --------------
if [ -f "$MODPATH/sepolicy.rule" ] && command -v magisk >/dev/null 2>&1; then
    magisk policy --live --file "$MODPATH/sepolicy.rule" 2>/dev/null || true
fi
chcon u:object_r:system_file:s0 "$MODPATH/post-fs-data.sh" 2>/dev/null || true
chcon -R u:object_r:system_file:s0 "$MODPATH/sepolicy.rule" 2>/dev/null || true

# --- (v2.0) Magisk DenyList / Zygisk coexistence (from v3.49) -----------
[ -f "$MODPATH/denylist.sh" ] && sh "$MODPATH/denylist.sh" >/dev/null 2>&1

# --- bootloader / verified-boot props (needed for Play Integrity) -----
RESETPROP=$(command -v resetprop 2>/dev/null)
[ -z "$RESETPROP" ] && [ -x /data/adb/ksu/bin/resetprop ] && RESETPROP=/data/adb/ksu/bin/resetprop
[ -z "$RESETPROP" ] && [ -x /data/adb/magisk/resetprop ] && RESETPROP=/data/adb/magisk/resetprop

resetprop_if_diff() {
    _cur=$($RESETPROP "$1" 2>/dev/null)
    [ "$_cur" = "$2" ] || $RESETPROP -n "$1" "$2" 2>/dev/null
}
delprop_if_exist() {
    $RESETPROP "$1" >/dev/null 2>&1 && $RESETPROP --delete "$1" 2>/dev/null
}

if [ -n "$RESETPROP" ]; then
    resetprop_if_diff ro.boot.warranty_bit 0
    resetprop_if_diff ro.vendor.boot.warranty_bit 0
    resetprop_if_diff ro.vendor.warranty_bit 0
    resetprop_if_diff ro.warranty_bit 0
    resetprop_if_diff ro.boot.fmp_config 1
    resetprop_if_diff ro.boot.dp_fw_check 1
    resetprop_if_diff ro.boot.realmebootstate green
    resetprop_if_diff ro.is_ever_orange 0
    resetprop_if_diff ro.crypto.state encrypted

    resetprop_if_diff ro.boot.vbmeta.hash_alg sha256
    resetprop_if_diff ro.boot.vbmeta.avb_version 1.0
    resetprop_if_diff ro.boot.vbmeta.invalidate_on_error yes
    for p in /dev/block/by-name/vbmeta /dev/block/by-name/vbmeta_a /dev/block/bootdevice/by-name/vbmeta; do
        [ -e "$p" ] && VBMETA_BLK="$p" && break
    done
    if [ -n "$VBMETA_BLK" ]; then
        VBMETA_SIZE=$(blockdev --getsize64 "$VBMETA_BLK" 2>/dev/null)
        [ -n "$VBMETA_SIZE" ] && resetprop_if_diff ro.boot.vbmeta.size "$VBMETA_SIZE"
    fi

    for PROP in $($RESETPROP | grep -oE 'ro.*.build.tags'); do
        resetprop_if_diff "$PROP" release-keys
    done
    for PROP in $($RESETPROP | grep -oE 'ro.*.build.type'); do
        resetprop_if_diff "$PROP" user
    done

    resetprop_if_diff ro.boot.veritymode enforcing
    resetprop_if_diff vendor.boot.veritymode enforcing
    resetprop_if_diff ro.boot.vbmeta.device_state locked
    resetprop_if_diff vendor.boot.vbmeta.device_state locked
    resetprop_if_diff vendor.boot.verifiedbootstate green
    resetprop_if_diff ro.boot.selinux enforcing
    resetprop_if_diff sys.oem_unlock_allowed 0
    delprop_if_exist persist.sys.pihooks.first_api_level
    for LP in ro.lineage.build.version ro.lineage.version ro.lineage.display.version ro.modversion ro.cm.version; do
        delprop_if_exist "$LP"
    done

    resetprop_if_diff ro.adb.secure 1
    delprop_if_exist ro.boot.verifiedbooterror
    delprop_if_exist ro.boot.verifyerrorpart
    resetprop_if_diff ro.boot.veritymode.managed yes
    resetprop_if_diff ro.debuggable 0
    resetprop_if_diff ro.force.debuggable 0
    resetprop_if_diff ro.secure 1
fi

# --- ROM spoof engines (v2.5) -----------------------------------------
# Disable custom-ROM pixel-prop / pihook / entryhook spoofers before GMS
# starts (only acts when one is detected). Opt out: touch
# /data/adb/falcon/rom_spoof_block_off
[ -f "$MODPATH/rom_spoof_block.sh" ] && sh "$MODPATH/rom_spoof_block.sh" >/dev/null 2>&1

# --- Samsung boot hardening (v1.4) ------------------------------------
# Samsung only: normalises verified-boot / warranty props and rebuilds the
# target list from packages.list before system_server starts.
[ -f "$MODPATH/samsung.sh" ] && sh "$MODPATH/samsung.sh" >/dev/null 2>&1

# --- Play Integrity spoof: fill gaps early (no GMS kill here) ---------
[ -f "$MODPATH/pif_deploy.sh" ] && sh "$MODPATH/pif_deploy.sh" ensure >/dev/null 2>&1

# --- Attested patch level ---------------------------------------------
# TEESimulator-RS's PatchLevelManager reads the active PIF prop from this
# global path and derives the attestation patch level + ro.build.version
# .security_patch from it, keeping attestation and PIF in lock-step.
if [ -f /data/adb/modules/falcon_tricky/attest.sh ] && \
   grep -q '^ATTEST=tee$' /data/adb/modules/falcon_tricky/attest.sh 2>/dev/null && \
   [ -s "$MODPATH/custom.pif.prop" ] && grep -q '^FINGERPRINT=' "$MODPATH/custom.pif.prop" 2>/dev/null; then
  cp -f "$MODPATH/custom.pif.prop" /data/adb/pif.prop 2>/dev/null
  chmod 644 /data/adb/pif.prop 2>/dev/null
fi

# --- (v2.0) mirror keybox to all engine paths before Zygote (Samsung OMK) -
[ -f "$MODPATH/kb_mirror.sh" ] && sh "$MODPATH/kb_mirror.sh" boot >/dev/null 2>&1
