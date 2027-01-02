#!/system/bin/sh
# FALCON INTEGRITY FIX - target.txt normalizer (v2.5)
#
# Usage: sh target_norm.sh [target.txt] [line ...]
#        (default file: /data/adb/store_falcon/target.txt)
#
# Any extra arguments are lines to ADD to the DEFAULT keybox section (before
# the first [keybox.xml] section) - e.g. a newly installed package or a manual
# "target add". That is the safe way to append: a plain `echo >> target.txt`
# would land after a [keybox.xml] section and silently assign the package to
# that keybox.
#
# The file is rewritten in the canonical shape the TEE engine reads:
#   - the four mandatory Google packages are ALWAYS present, ALWAYS in the
#     default section, and ALWAYS in generate mode ("!"):
#       com.google.android.gms!  com.google.android.gms.unstable!
#       com.android.vending!     com.google.android.gsf!
#   - every package appears once (first occurrence wins, suffix and keybox kept)
#   - per-package suffixes are preserved:  !  generate   ?  patch   (none) auto
#   - per-package keybox sections are preserved and grouped at the end:
#       [other.xml]
#       com.example.app
#     (only sections that still have at least one package are written)
#   - the default keybox section always comes first; sections are sorted
#   - the result is written atomically (tmp + mv), 644 root:root system_file,
#     and .target_count next to the file is refreshed.

if [ $# -ge 1 ] && [ -n "$1" ]; then
  TARGET="$1"
  shift
else
  TARGET=/data/adb/store_falcon/target.txt
fi
CONFIG_DIR="${TARGET%/*}"
[ -d "$CONFIG_DIR" ] || { CONFIG_DIR=/data/adb/store_falcon; TARGET="$CONFIG_DIR/${TARGET##*/}"; }
TARGET="$CONFIG_DIR/${TARGET##*/}"

FORCED_PKGS="com.google.android.gms com.google.android.gms.unstable com.android.vending com.google.android.gsf"

TMP="$TARGET.norm.$$"
awk -v forced="$FORCED_PKGS" -v adds="$*" '
  BEGIN {
    nf = split(forced, fa, " ");
    for (i = 1; i <= nf; i++) {
      p = fa[i];
      F[p] = 1; seen[p] = 1;
      n++; ord[n] = p; sfx[p] = "!"; kbo[p] = "-";
    }
    nkb = 0; curkb = "";
    # lines to add: default section, suffix (! / ?) honoured
    na = split(adds, aa, " ");
    for (i = 1; i <= na; i++) {
      line = aa[i];
      if (line == "") continue;
      p = line; suf = "";
      if (p ~ /!$/) { suf = "!"; p = substr(p, 1, length(p) - 1); }
      else if (p ~ /\?$/) { suf = "?"; p = substr(p, 1, length(p) - 1); }
      if (p !~ /^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$/) continue;
      if (p in seen) continue;
      seen[p] = 1;
      n++; ord[n] = p; sfx[p] = suf; kbo[p] = "-";
    }
  }
  {
    line = $0;
    gsub(/\r/, "", line);
    sub(/^[ \t]+/, "", line);
    sub(/[ \t]+$/, "", line);
    if (line == "" || substr(line, 1, 1) == "#") next;
    if (line ~ /^\[[A-Za-z0-9_.-]+\.xml\]$/) {
      kb = substr(line, 2, length(line) - 2);
      if (kb == "keybox.xml") curkb = "";
      else {
        curkb = kb;
        if (!(kb in kbseen)) { kbseen[kb] = 1; nkb++; kbord[nkb] = kb; }
      }
      next;
    }
    p = line; suf = "";
    if (p ~ /!$/) { suf = "!"; p = substr(p, 1, length(p) - 1); }
    else if (p ~ /\?$/) { suf = "?"; p = substr(p, 1, length(p) - 1); }
    if (p !~ /^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$/) next;
    if (p in seen) next;
    seen[p] = 1;
    kb = (curkb == "" ? "-" : curkb);
    if (p in F) { suf = "!"; kb = "-"; }
    n++; ord[n] = p; sfx[p] = suf; kbo[p] = kb;
  }
  END {
    for (i = 1; i <= n; i++) {
      p = ord[i];
      if (kbo[p] == "-") print p sfx[p];
    }
    for (a = 1; a <= nkb; a++)
      for (b = a + 1; b <= nkb; b++)
        if (kbord[b] < kbord[a]) { t = kbord[a]; kbord[a] = kbord[b]; kbord[b] = t; }
    for (j = 1; j <= nkb; j++) {
      k = kbord[j]; any = 0;
      for (i = 1; i <= n; i++) if (kbo[ord[i]] == k) { any = 1; break; }
      if (!any) continue;
      print "";
      print "[" k "]";
      for (i = 1; i <= n; i++) if (kbo[ord[i]] == k) print ord[i] sfx[ord[i]];
    }
  }
' "$TARGET" > "$TMP" 2>/dev/null

if [ ! -s "$TMP" ]; then
  rm -f "$TMP" 2>/dev/null
  # never leave the engine without a target list: fall back to the forced four
  printf '%s\n' com.google.android.gms! com.google.android.gms.unstable! com.android.vending! com.google.android.gsf! > "$TARGET" 2>/dev/null
  chmod 644 "$TARGET" 2>/dev/null
  printf '%s\n' 4 > "$CONFIG_DIR/.target_count" 2>/dev/null
  exit 1
fi

if mv -f "$TMP" "$TARGET" 2>/dev/null; then
  chown root:root "$TARGET" 2>/dev/null
  chmod 644 "$TARGET" 2>/dev/null
  command -v chcon >/dev/null 2>&1 && chcon u:object_r:system_file:s0 "$TARGET" 2>/dev/null
  printf '%s\n' "$(grep -c . "$TARGET" 2>/dev/null)" > "$CONFIG_DIR/.target_count" 2>/dev/null
  exit 0
fi

rm -f "$TMP" 2>/dev/null
exit 1
