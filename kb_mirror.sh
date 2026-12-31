#!/system/bin/sh
# FALCON INTEGRITY FIX - mirror the active keybox to every engine path (v2.0)
# Ported from v3.49: Samsung devices / TrickyStore legacy / TEESim / OMK can
# read the keybox from different paths. v1.9 only wrote /data/adb/store_falcon,
# so a Samsung ROM looking at /data/misc/keystore/omk/keybox.xml or
# /data/adb/tricky_store/keybox.xml never saw our current keybox.
#
# Usage: sh kb_mirror.sh [install|boot]

MODDIR="${0%/*}"
[ -d "$MODDIR" ] || MODDIR="/data/adb/modules/falcon_integrity_fix"
SRC="$MODDIR/keybox.xml"
ACTIVE=/data/adb/store_falcon/keybox.xml

_SRC_TAG=$(tr -d ' \t\r\n' < /data/adb/falcon/.token_source 2>/dev/null)
if [ "$_SRC_TAG" = "custom" ]; then
  # User explicitly chose a custom keybox: mirror the live one, never touch
  # the custom slot cache.
  SRC="$ACTIVE"
else
  [ "${1:-boot}" = "install" ] && SRC="$MODDIR/keybox.xml"
fi
[ -s "$SRC" ] && grep -q '<AndroidAttestation' "$SRC" 2>/dev/null || exit 0

for D in /data/adb/store_falcon /data/adb/teesim /data/adb/tricky_store /data/misc/keystore/omk; do
  [ -d "$D" ] || mkdir -p "$D" 2>/dev/null
  [ -d "$D" ] || continue
  # (v2.4) the keybox directory must be traversable (755) so the keystore /
  # checker path can actually open the 644 keybox.xml inside it.
  chmod 755 "$D" 2>/dev/null
  K="$D/keybox.xml"
  if [ -f "$K" ] && cmp -s "$SRC" "$K" 2>/dev/null; then
    chmod 644 "$K" 2>/dev/null
    chown 0:0 "$K" 2>/dev/null
    chcon u:object_r:system_file:s0 "$K" 2>/dev/null
    continue
  fi
  # Some Samsung/TrickyStore installs mark the keybox immutable (+i).
  chattr -i "$K" 2>/dev/null || true
  [ -x "$MODDIR/busybox" ] && "$MODDIR/busybox" chattr -i "$K" 2>/dev/null || true
  cp -f "$SRC" "$K" 2>/dev/null
  chmod 644 "$K" 2>/dev/null
  chown 0:0 "$K" 2>/dev/null
  chcon u:object_r:system_file:s0 "$K" 2>/dev/null
done

# Also refresh the slot cache so falcon_keybox.sh sync --boot cannot restore
# a stale keybox on the next boot (only for the bundled keybox).
if [ "$_SRC_TAG" != "custom" ]; then
  mkdir -p /data/adb/falcon/.slots /data/adb/falcon 2>/dev/null
  cp -f "$SRC" /data/adb/falcon/.token_cache 2>/dev/null
  cp -f "$SRC" /data/adb/falcon/.token_bundle 2>/dev/null
  chmod 600 /data/adb/falcon/.token_cache /data/adb/falcon/.token_bundle 2>/dev/null
  printf 'bundled\n' > /data/adb/falcon/.token_source 2>/dev/null
  chmod 600 /data/adb/falcon/.token_source 2>/dev/null
fi

exit 0
