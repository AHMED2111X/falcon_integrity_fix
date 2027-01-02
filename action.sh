#!/system/bin/sh
# FALCON INTEGRITY FIX - Action button
#
# Pressing [Action] in the root manager:
#   - prints the live status (TEE engine, keybox, targets, fingerprint)
#   - re-applies / enforces the spoof configuration
#   - restarts the Google stack so it reloads it
#
# A button press is explicit, so the restart happens even when nothing
# changed on disk.

MODDIR="${0%/*}"
CONFIG_DIR=/data/adb/store_falcon
PIFD=/data/adb/modules/falcon_tricky

# (v2.5) run under busybox ash: newer Magisk Alpha starts action.sh with
# mksh/toybox sh. Probe first (in mksh a bare `set +o standalone` is a fatal
# special-builtin error); AS_ASH marks the hop so it happens only once.
if [ -z "$AS_ASH" ]; then
  for _bb in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox \
             /data/adb/modules/busybox-ndk/system/*/busybox "$MODDIR/busybox"; do
    if [ -x "$_bb" ]; then
      export AS_ASH=1
      exec "$_bb" sh "$MODDIR/action.sh" "$@"
    fi
  done
fi
(set +o standalone) 2>/dev/null && set +o standalone
unset ASH_STANDALONE

# (v2.0) Samsung-tested live SELinux policy + keybox mirror (from v3.49)
if [ -f "$MODDIR/sepolicy.rule" ] && command -v magisk >/dev/null 2>&1; then
  magisk policy --live --file "$MODDIR/sepolicy.rule" 2>/dev/null || true
fi
[ -f "$MODDIR/kb_mirror.sh" ] && sh "$MODDIR/kb_mirror.sh" boot >/dev/null 2>&1
# (v2.4) readable engine config (755 dir / 644 keybox) + patch-level sync
chmod 755 "$CONFIG_DIR" 2>/dev/null
[ -f "$CONFIG_DIR/keybox.xml" ] && chmod 644 "$CONFIG_DIR/keybox.xml" 2>/dev/null
[ -f "$CONFIG_DIR/keybox.xml.bak" ] && chmod 600 "$CONFIG_DIR/keybox.xml.bak" 2>/dev/null
[ -f "$CONFIG_DIR/target.txt" ] && chmod 644 "$CONFIG_DIR/target.txt" 2>/dev/null
[ -f "$CONFIG_DIR/security_patch.txt" ] && chmod 644 "$CONFIG_DIR/security_patch.txt" 2>/dev/null
[ -f "$MODDIR/boot_props.sh" ] && sh "$MODDIR/boot_props.sh" >/dev/null 2>&1

say() { echo "$1"; }

say "================================"
say " FALCON INTEGRITY FIX - ACTION"
say "================================"

# --- status -----------------------------------------------------------
if pidof TEESimulator >/dev/null 2>&1 || pidof supervisor >/dev/null 2>&1; then
  say "- TEE engine : running"
else
  say "- TEE engine : stopped - enable FALCON TRICKY and reboot"
fi

if [ -s "$CONFIG_DIR/keybox.xml" ]; then
  say "- keybox     : $(wc -c < "$CONFIG_DIR/keybox.xml") bytes ($CONFIG_DIR/keybox.xml)"
else
  say "- keybox     : MISSING"
fi

[ -s "$CONFIG_DIR/target.txt" ] && say "- targets    : $(grep -c . "$CONFIG_DIR/target.txt") apps"

FP=$(grep -m1 '^FINGERPRINT=' "$PIFD/custom.pif.prop" 2>/dev/null | cut -d= -f2-)
[ -n "$FP" ] && say "- fingerprint: $FP"

# (v2.2) Zygisk host + KernelSU UAPI (Zygisk Next 1.5.4+ needs UAPI 7)
if [ -f "$MODDIR/zygisk_host.sh" ]; then
  . "$MODDIR/zygisk_host.sh"
  if _zh=$(zygisk_host); then
    say "- Zygisk     : $_zh"
  else
    [ "$(root_kind)" = "kernelsu" ] && say "- KernelSU UAPI: $(ksu_uapi)"
    say "- Zygisk     : NONE - $(zygisk_hint)"
  fi
fi

# (v2.3) refresh the module cards right now (main + FALCON TRICKY)
if [ -f "$MODDIR/card.sh" ]; then
  _card=$(sh "$MODDIR/card.sh" main "$MODDIR" 2>/dev/null)
  [ -n "$_card" ] && say "- card       : $_card"
fi
if [ -f /data/adb/modules/falcon_tricky/card.sh ]; then
  sh /data/adb/modules/falcon_tricky/card.sh engine /data/adb/modules/falcon_tricky >/dev/null 2>&1
fi

# --- re-apply ---------------------------------------------------------
say "- re-applying the spoof configuration ..."
[ -f "$MODDIR/pif_deploy.sh" ] && sh "$MODDIR/pif_deploy.sh" boot >/dev/null 2>&1

say "- restarting the Google stack (GMS / Play Store) ..."
[ -f "$MODDIR/killpi.sh" ] && sh "$MODDIR/killpi.sh" >/dev/null 2>&1

say "- done. Open the integrity checker once after ~1 minute."
exit 0
