#!/system/bin/sh
# FALCON INTEGRITY FIX - target list builder (v2.4)
#
# Builds /data/adb/store_falcon/target.txt from the on-disk package database
# instead of trusting `pm list packages`, whose binder call returns an empty
# list when system_server is unstable (Samsung + Xposed modules).
#
# target.txt format (read by the TEE engine):
#   <package>     auto mode
#   <package>!    generate mode - the certificate chain is built from the
#                 keybox no matter what the real TEE reports
#   <package>?    patch mode
#   #...          comment
#
# The Google trio (GMS / GSF / Play Store) is ALWAYS written with "!" so the
# hardware keybox is used for it even when the real TEE fails or reports a
# broken state (the usual "why is my keybox not working" cause on locked-down
# OEM ROMs). OEM wallet / store apps that legitimately call Play Integrity
# (Samsung Pay / Wallet / Galaxy Store, ...) are added when installed.
#
# The write is atomic and a short candidate list can never replace a good one.

CONFIG_DIR=${FALCON_CONFIG_DIR:-/data/adb/store_falcon}
TARGET="$CONFIG_DIR/target.txt"
SRC=${FALCON_PACKAGES_LIST:-/data/system/packages.list}
# Forced Google packages: always present, always in generate mode ("!").
FORCED_LINES="com.google.android.gms!
com.google.android.gms.unstable!
com.android.vending!
com.google.android.gsf!"
# OEM payment / wallet / store apps: added only when actually installed.
OEM_LIST="com.samsung.android.spay
com.samsung.android.samsungpay.gear
com.samsung.android.spaytui
com.samsung.android.app.spage
com.sec.android.app.samsungapps
com.huawei.wallet
com.huawei.android.hwpay
com.miui.securitycenter
com.xiaomi.market
com.oneplus.opbackup
com.oplus.wallet
com.google.android.apps.walletnfcrel
com.google.android.apps.nbu.paisa.user"
MIN_ENTRIES=50

logmsg() { log -t FALCON-TRICKY "[target] $*" 2>/dev/null || echo "[target] $*"; }

mkdir -p "$CONFIG_DIR" 2>/dev/null

NEW="$TARGET.new.$$"
ALL="$NEW.all"
: > "$NEW" || exit 1
: > "$ALL" || exit 1

# Source 1: the package database every Android keeps on disk (no binder,
# no system_server). "<package> <uid> <gid> <debuggable> ..."
if [ -r "$SRC" ]; then
  awk 'NF >= 1 { print $1 }' "$SRC" 2>/dev/null >> "$ALL"
fi

# Source 2: pm list packages (fast when system_server is healthy, empty when
# it is not - collected with a timeout so a stuck binder call cannot hang us).
if command -v timeout >/dev/null 2>&1; then
  timeout 5 pm list packages 2>/dev/null | cut -d: -f2 >> "$ALL"
else
  pm list packages 2>/dev/null | cut -d: -f2 >> "$ALL"
fi

# Keep only valid package names, drop duplicates.
sed 's/[[:space:]]*$//' "$ALL" 2>/dev/null \
  | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$' \
  | sort -u > "$ALL.s" 2>/dev/null

# Base list: every installed package except the forced Google names (they
# are appended below in generate mode, so a plain duplicate can never
# shadow them).
grep -vxF -e com.google.android.gms -e com.google.android.gms.unstable \
  -e com.android.vending -e com.google.android.gsf "$ALL.s" 2>/dev/null > "$NEW"

# OEM wallet / store apps, only when installed.
for p in $OEM_LIST; do
  grep -qxF "$p" "$ALL.s" 2>/dev/null && echo "$p" >> "$NEW"
done

# The forced Google lines, unconditionally, last.
printf '%s\n' "$FORCED_LINES" >> "$NEW"

sort -u "$NEW" 2>/dev/null | grep -v '^$' > "$NEW.s" 2>/dev/null
rm -f "$NEW" "$ALL" "$ALL.s" 2>/dev/null

count=$(grep -c . "$NEW.s" 2>/dev/null)
case "$count" in ''|*[!0-9]*) count=0 ;; esac

if [ "$count" -lt "$MIN_ENTRIES" ]; then
  # Too few candidates: keep the existing list, but never leave the file
  # missing or empty (an empty list breaks the keybox coverage 3/3).
  if [ ! -s "$TARGET" ]; then
    printf '%s\n' "$FORCED_LINES" > "$TARGET" 2>/dev/null
    chmod 644 "$TARGET" 2>/dev/null
  fi
  rm -f "$NEW.s" 2>/dev/null
  logmsg "rebuild skipped (only $count candidates) - kept existing list"
  exit 1
fi

if mv -f "$NEW.s" "$TARGET" 2>/dev/null; then
  chown root:root "$TARGET" 2>/dev/null
  chmod 644 "$TARGET" 2>/dev/null
  command -v chcon >/dev/null 2>&1 && chcon u:object_r:system_file:s0 "$TARGET" 2>/dev/null
  printf '%s\n' "$count" > "$CONFIG_DIR/.target_count" 2>/dev/null
  logmsg "target rebuilt: $count entries"
  exit 0
fi

rm -f "$NEW.s" 2>/dev/null
log "rebuild failed: cannot replace $TARGET"
exit 1
