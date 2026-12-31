#!/system/bin/sh
# FALCON INTEGRITY FIX - Magisk DenyList entries for the Play stack (v2.4)
#
# Adds the Google Play stack (every GMS process, GSF, Play Store) and a few
# integrity-checker apps to Magisk's DenyList so a hider (Shamiko, or the
# Zygisk Next / ReZygisk denylist) scrubs the module's mounts out of them.
#
# Entries only: the "Enforce DenyList" toggle is NEVER touched. With a hider
# the enforcement stays OFF by design and the list is what the hider reads.
# Entries are added per process, so the processes that run the integrity /
# SafetyNet check (unstable, persistent, ui, :snet) are each covered.
#
# When enforcement is ON (the classic built-in Magisk Zygisk path) a
# denylisted process gets no Zygisk modules at all - adding GMS there would
# strip the Play Integrity spoof from it - so in that one case the list is
# left exactly as the user set it.
#
# Magisk only: KernelSU / APatch keep their hide list in the manager and have
# no equivalent CLI. Everything fails quietly when there is nothing to drive.

command -v magisk >/dev/null 2>&1 || exit 0

# `ls` prints the list regardless of the enforcement toggle; it fails only
# when the DenyList is unavailable (Zygisk off entirely) - bail quietly then.
have=$(magisk --denylist ls 2>/dev/null) || exit 0

# Enforcement ON -> leave the list untouched (never flip the toggle).
if magisk --denylist status >/dev/null 2>&1; then exit 0; fi

# "<package> <process>" per line.
ENTRIES="com.google.android.gms com.google.android.gms
com.google.android.gms com.google.android.gms.unstable
com.google.android.gms com.google.android.gms.persistent
com.google.android.gms com.google.android.gms.ui
com.google.android.gms com.google.android.gms:snet
com.google.android.gsf com.google.android.gsf
com.android.vending com.android.vending
com.android.vending com.android.vending:background
com.google.android.gm com.google.android.gm
com.anu.developers3k.rootchecker com.anu.developers3k.rootchecker
gr.nikolasspyr.integritycheck gr.nikolasspyr.integritycheck
io.github.vvb2060.keyattestation io.github.vvb2060.keyattestation"

printf '%s\n' "$ENTRIES" | while IFS=' ' read -r _pkg _proc; do
  [ -n "$_pkg" ] || continue
  # ls prints "<package>|<process>" lines; skip when the exact pair is there.
  printf '%s\n' "$have" | grep -qxF "$_pkg|$_proc" && continue
  magisk --denylist add "$_pkg" "$_proc" >/dev/null 2>&1
done

log -t FALCON-TRICKY "[denylist] Play stack entries synced (enforcement left as-is)" 2>/dev/null
exit 0
