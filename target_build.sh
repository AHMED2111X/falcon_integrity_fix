#!/system/bin/sh
# FALCON INTEGRITY FIX - target list builder (v2.5)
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
#   [file.xml]    per-package keybox section (the packages after it use that
#                 keybox file instead of keybox.xml)
#   #...          comment
#
# (v2.5) Per-app choices made in the WebUI - the mode suffix (! / ?) and the
# keybox section a package sits in - are preserved across every rebuild: the
# existing target.txt is read first, its spec is replayed onto the freshly
# discovered package list, and packages that are no longer installed are
# dropped. The four mandatory Google packages are always written in generate
# mode ("!") in the default section, so the hardware keybox is used for them
# even when the real TEE fails or reports a broken state (the usual "why is my
# keybox not working" cause on locked-down OEM ROMs). OEM wallet / store apps
# that legitimately call Play Integrity (Samsung Pay / Wallet / Galaxy Store,
# ...) are added when installed.
#
# The write is atomic and a short candidate list can never replace a good one.

CONFIG_DIR=${FALCON_CONFIG_DIR:-/data/adb/store_falcon}
TARGET="$CONFIG_DIR/target.txt"
SRC=${FALCON_PACKAGES_LIST:-/data/system/packages.list}
# Forced Google packages: always present, always in generate mode ("!").
FORCED_PKGS="com.google.android.gms com.google.android.gms.unstable com.android.vending com.google.android.gsf"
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
SPEC="$NEW.spec"
: > "$NEW" || exit 1
: > "$ALL" || exit 1
: > "$SPEC" || exit 1

# (v2.5) 1. remember the per-app spec of the list we are about to replace:
#   pkg|<suffix>|<keybox file or ->
# (first occurrence wins; section lines set the keybox for what follows)
if [ -s "$TARGET" ]; then
  awk '
    {
      line = $0;
      gsub(/\r/, "", line);
      sub(/^[ \t]+/, "", line);
      sub(/[ \t]+$/, "", line);
      if (line == "" || substr(line, 1, 1) == "#") next;
      if (line ~ /^\[[A-Za-z0-9_.-]+\.xml\]$/) {
        kb = substr(line, 2, length(line) - 2);
        cur = (kb == "keybox.xml") ? "-" : kb;
        next;
      }
      p = line; suf = "";
      if (p ~ /!$/) { suf = "!"; p = substr(p, 1, length(p) - 1); }
      else if (p ~ /\?$/) { suf = "?"; p = substr(p, 1, length(p) - 1); }
      if (p !~ /^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$/) next;
      if (p in seen) next;
      seen[p] = 1;
      printf "%s|%s|%s\n", p, suf, ((cur == "") ? "-" : cur);
    }
  ' "$TARGET" > "$SPEC" 2>/dev/null
fi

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

# (v2.5) 2. build the new list: forced four first (always "!"), then every
# installed package with its remembered suffix/keybox, default section first,
# then one [keybox.xml] section per assigned keybox (sorted).
awk -v forced="$FORCED_PKGS" -v specf="$SPEC" '
  BEGIN {
    nf = split(forced, fa, " ");
    for (i = 1; i <= nf; i++) F[fa[i]] = 1;
    while ((getline ln < specf) > 0) {
      n = split(ln, sp, "|");
      if (n >= 3) { has[sp[1]] = 1; suf[sp[1]] = sp[2]; kbof[sp[1]] = sp[3]; }
    }
    close(specf);
    n = 0; nkb = 0;
  }
  {
    p = $1; gsub(/\r/, "", p);
    if (p !~ /^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$/) next;
    if (p in F) next;
    if (p in seen) next;
    seen[p] = 1;
    n++; ord[n] = p;
    s = (p in has) ? suf[p] : "";
    k = (p in has) ? kbof[p] : "-";
    if (k == "") k = "-";
    sfx[p] = s; kbo[p] = k;
    if (k != "-") { if (!(k in kbs)) { kbs[k] = 1; nkb++; kbord[nkb] = k; } }
  }
  END {
    for (i = 1; i <= nf; i++) print fa[i] "!";
    for (i = 1; i <= n; i++) if (kbo[ord[i]] == "-") print ord[i] sfx[ord[i]];
    for (a = 1; a <= nkb; a++)
      for (b = a + 1; b <= nkb; b++)
        if (kbord[b] < kbord[a]) { t = kbord[a]; kbord[a] = kbord[b]; kbord[b] = t; }
    for (j = 1; j <= nkb; j++) {
      k = kbord[j];
      print "";
      print "[" k "]";
      for (i = 1; i <= n; i++) if (kbo[ord[i]] == k) print ord[i] sfx[ord[i]];
    }
  }
' "$ALL.s" > "$NEW.s" 2>/dev/null
rm -f "$NEW" "$ALL" "$ALL.s" "$SPEC" 2>/dev/null

count=$(grep -c . "$NEW.s" 2>/dev/null)
case "$count" in ''|*[!0-9]*) count=0 ;; esac

if [ "$count" -lt "$MIN_ENTRIES" ]; then
  # Too few candidates: keep the existing list, but never leave the file
  # missing or empty (an empty list breaks the keybox coverage 3/3).
  if [ ! -s "$TARGET" ]; then
    printf '%s\n' com.google.android.gms! com.google.android.gms.unstable! com.android.vending! com.google.android.gsf! > "$TARGET" 2>/dev/null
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
