#!/system/bin/sh
# FALCON INTEGRITY FIX - conflict scan (v1.7)
# Disables known conflicting modules that fight the TEE engine / target list
# or double-hook Play Integrity. Called at install time (customize.sh) and on
# every boot (service.sh), because a conflicting module may be installed
# after this module is already in place.
#
# The user's root manager honors a `disable` marker on the next boot, while
# `remove` schedules deletion; touching both covers Magisk / KernelSU /
# KernelSU Next / APatch. Our own ids are never touched.
# Exit code = number of conflicting modules found/handled.

PIF_CONFLICTS='
playintegrityfix
playintegrityfork
play_integrity_fix
playcurl
playcurlNEXT
pif_strong
pif_force
'

ENGINE_CONFLICTS='
tricky_store
tricky_store_v2
TrickyStore
tee_simulator
TEESimulator
TEESimulator-RS
safetynet-fix
Universal_SafetyNet_Fix
MagiskHidePropsConf
TA_utl
tricky_addon
TA_enhanced
tsupport-advance
Yurikey
specter
'

SELF_IDS="falcon_integrity_fix falcon_tricky"
LOG="${1:-/dev/null}"
removed=0

for c in $PIF_CONFLICTS $ENGINE_CONFLICTS; do
  case " $SELF_IDS " in
    *" $c "*) continue ;;
  esac
  d="/data/adb/modules/$c"
  if [ -d "$d" ]; then
    touch "$d/disable" "$d/remove" 2>/dev/null
    # Upstream uninstall.sh reverts persist-props some modules leave behind.
    [ -f "$d/uninstall.sh" ] && sh "$d/uninstall.sh" >/dev/null 2>&1
    removed=$((removed + 1))
    echo "disabled conflicting module: $c" >> "$LOG" 2>/dev/null
  fi
  # Stale modules_update copies become next-boot installs if left behind.
  if [ -d "/data/adb/modules_update/$c" ]; then
    rm -rf "/data/adb/modules_update/$c" 2>/dev/null
    removed=$((removed + 1))
    echo "removed staged conflicting module: $c" >> "$LOG" 2>/dev/null
  fi
done

exit $removed
