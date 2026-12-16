#!/system/bin/sh
# FALCON INTEGRITY FIX - target list builder (v1.4)
#
# Builds /data/adb/store_falcon/target.txt from the on-disk package database
# instead of trusting `pm list packages`, whose binder call returns an empty
# list when system_server is unstable (Samsung + Xposed modules). The three
# mandatory Google packages are always present, the write is atomic and a
# short candidate list can never replace a good one.

CONFIG_DIR=${FALCON_CONFIG_DIR:-/data/adb/store_falcon}
TARGET="$CONFIG_DIR/target.txt"
SRC=${FALCON_PACKAGES_LIST:-/data/system/packages.list}
MANDATORY="com.google.android.gms com.google.android.gms.unstable com.android.vending"
MIN_ENTRIES=50

logmsg() { log -t FALCON-TRICKY "[target] $*" 2>/dev/null || echo "[target] $*"; }

mkdir -p "$CONFIG_DIR" 2>/dev/null

NEW="$TARGET.new.$$"
: > "$NEW" || exit 1

# Source 1: the package database every Android keeps on disk (no binder,
# no system_server). "<package> <uid> <gid> <debuggable> ..."
if [ -r "$SRC" ]; then
  awk 'NF >= 1 { print $1 }' "$SRC" 2>/dev/null >> "$NEW"
fi

# Source 2: pm list packages (fast when system_server is healthy, empty when
# it is not - collected with a timeout so a stuck binder call cannot hang us).
if command -v timeout >/dev/null 2>&1; then
  timeout 5 pm list packages 2>/dev/null | cut -d: -f2 >> "$NEW"
else
  pm list packages 2>/dev/null | cut -d: -f2 >> "$NEW"
fi

# Source 3: the mandatory packages, unconditionally.
for p in $MANDATORY; do
  echo "$p" >> "$NEW"
done

# Keep only valid package names, drop duplicates, sort.
sed 's/[[:space:]]*$//' "$NEW" 2>/dev/null \
  | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$' \
  | sort -u > "$NEW.s" 2>/dev/null
rm -f "$NEW" 2>/dev/null

count=$(grep -c . "$NEW.s" 2>/dev/null)
case "$count" in ''|*[!0-9]*) count=0 ;; esac

if [ "$count" -lt "$MIN_ENTRIES" ]; then
  # Too few candidates: keep the existing list, but never leave the file
  # missing or empty (an empty list breaks the keybox coverage 3/3).
  if [ ! -s "$TARGET" ]; then
    printf '%s\n' $MANDATORY > "$TARGET" 2>/dev/null
    chmod 644 "$TARGET" 2>/dev/null
  fi
  rm -f "$NEW.s" 2>/dev/null
  logmsg "rebuild skipped (only $count candidates) - kept existing list"
  exit 1
fi

if mv -f "$NEW.s" "$TARGET" 2>/dev/null; then
  chown root:root "$TARGET" 2>/dev/null
  chmod 644 "$TARGET" 2>/dev/null
  printf '%s\n' "$count" > "$CONFIG_DIR/.target_count" 2>/dev/null
  logmsg "target rebuilt: $count entries"
  exit 0
fi

rm -f "$NEW.s" 2>/dev/null
log "rebuild failed: cannot replace $TARGET"
exit 1
