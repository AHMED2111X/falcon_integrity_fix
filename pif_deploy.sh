#!/system/bin/sh
# Play Integrity spoof half - PlayIntegrityFork.
#
# The compiled zygisk engine (libplayintegrityfix.so, in zygisk/) reads its
# dex and prop files from a fixed mirror path, /data/adb/modules/falcon_tricky
# (the FALCON TRICKY module directory itself), so this script keeps that
# mirror in sync:
#   - classes.dex from the module
#   - pif.prop -> custom.pif.prop through the bundled migrate.sh
#   - STRONG spoof flags enforced (spoofProvider=0: the TEE engine supplies
#     the hardware-attested keystore provider)
#
# Modes:
#   install   after flashing: fill the mirror, no GMS kill
#   ensure    post-fs-data: fill gaps only
#   boot      late boot: apply, and restart GMS/Play only if something changed

MODDIR="${0%/*}"
PIFD=/data/adb/modules/falcon_tricky
MODE="${1:-boot}"

mkdir -p "$PIFD" 2>/dev/null
chmod 755 "$PIFD" 2>/dev/null

CHANGED=0

# 0) (v1.9) self-heal: an interrupted write or an overlay copy-up during a
# module update can leave a prop file zero-filled (NUL bytes) with only the
# appended flags intact. Such a file has no FINGERPRINT, so Play Integrity
# silently falls back to the real build (BASIC only, seen on a NP05J tablet).
# Validate before use: keep a .corrupt copy aside and let the seeding /
# migration below rebuild from the module's clean pif.prop.
_prop_ok() {
    [ -s "$1" ] || return 1
    grep -q '^FINGERPRINT=.*/' "$1" 2>/dev/null || return 1
    if command -v tr >/dev/null 2>&1; then
        _nul=$(tr -d '\000' < "$1" 2>/dev/null | wc -c)
        _all=$(wc -c < "$1" 2>/dev/null)
        case "$_nul" in ''|*[!0-9]*) return 1 ;; esac
        case "$_all" in ''|*[!0-9]*) return 1 ;; esac
        [ "$_nul" -eq "$_all" ] || return 1
    fi
    return 0
}
for _f in "$PIFD/pif.prop" "$PIFD/custom.pif.prop" /data/adb/pif.prop; do
    [ -f "$_f" ] || continue
    if ! _prop_ok "$_f"; then
        mv -f "$_f" "$_f.corrupt" 2>/dev/null || rm -f "$_f" 2>/dev/null
        CHANGED=1
    fi
done
for _j in "$PIFD/custom.pif.json" "$PIFD/pif.json" /data/adb/pif.json; do
    [ -f "$_j" ] || continue
    if ! grep -q '"FINGERPRINT"' "$_j" 2>/dev/null; then
        mv -f "$_j" "$_j.corrupt" 2>/dev/null
        CHANGED=1
    fi
done

# 1) the dex companion the engine loads
if [ -s "$MODDIR/classes.dex" ] && ! cmp -s "$MODDIR/classes.dex" "$PIFD/classes.dex"; then
    cp -f "$MODDIR/classes.dex" "$PIFD/classes.dex" && CHANGED=1
fi

# 2) seed pif.prop once - never overwrite a user file
if [ ! -s "$PIFD/pif.prop" ] && [ -s "$MODDIR/pif.prop" ]; then
    cp -f "$MODDIR/pif.prop" "$PIFD/pif.prop" && CHANGED=1
fi

# 3) migrate pif.prop -> custom.pif.prop (Fork's own migrator, forced:
#    the seeded prop already carries ro.* lines, which migrate.sh would
#    otherwise treat as "already migrated")
if [ -s "$PIFD/pif.prop" ] && [ ! -s "$PIFD/custom.pif.prop" ]; then
    # a file that already carries the migrated System-Properties lines is
    # finished: migrate.sh refuses it, so use it as-is
    if grep -qE '^[[:space:]]*#?[[:space:]]*\*(api_level|\.build\.id)=' "$PIFD/pif.prop" 2>/dev/null; then
        cp -f "$PIFD/pif.prop" "$PIFD/custom.pif.prop" && CHANGED=1
    else
        sh "$MODDIR/migrate.sh" -i -f -a "$PIFD/pif.prop" >/dev/null 2>&1
        [ -s "$PIFD/custom.pif.prop" ] && CHANGED=1
    fi
fi

# 4) enforce the STRONG flags on every prop file the engine may read
_svf=1
_sdk=$(getprop ro.build.version.sdk 2>/dev/null)
case "$_sdk" in ''|*[!0-9]*) : ;; *) [ "$_sdk" -le 32 ] && _svf=0 ;; esac
for _f in "$PIFD/custom.pif.prop" "$PIFD/pif.prop"; do
    [ -f "$_f" ] || continue
    for _kv in spoofProvider=0 spoofVendingFinger=$_svf spoofBuild=1 spoofProps=1 spoofSignature=0 spoofVendingSdk=0; do
        _k="${_kv%=*}"; _v="${_kv#*=}"
        if grep -qE "^${_k}=" "$_f"; then
            sed -i "s|^${_k}=.*|${_k}=${_v}|" "$_f"
        else
            echo "${_k}=${_v}" >> "$_f"
        fi
    done
done
# Android 10-12L (real SDK <= 32): spoofVendingFinger breaks Play Integrity,
# so it stays 0 — also on any JSON copies apply_pif.sh may have generated.
if [ "$_svf" = "0" ]; then
    for _jf in "$PIFD/custom.pif.json" "$PIFD/pif.json" /data/adb/pif.json "$MODDIR/custom.pif.json"; do
        [ -f "$_jf" ] || continue
        if grep -q '"spoofVendingFinger"' "$_jf" 2>/dev/null; then
            sed -i 's|"spoofVendingFinger"[[:space:]]*:[[:space:]]*"[^"]*"|"spoofVendingFinger": "0"|' "$_jf" 2>/dev/null
        fi
    done
fi
chmod 644 "$PIFD/classes.dex" "$PIFD"/*.prop 2>/dev/null

# 5) restart the Google stack only when something actually changed
if [ "$MODE" = "boot" ] && [ "$CHANGED" = "1" ] && [ -f "$MODDIR/killpi.sh" ]; then
    sh "$MODDIR/killpi.sh" >/dev/null 2>&1
fi
exit 0
