# shellcheck disable=SC2034
SKIPUNZIP=1
MIN_SDK=29
CONFIG_DIR=/data/adb/store_falcon
ENGINE_ID=falcon_tricky

# --- (v2.0) Samsung-tested SELinux policy (from v3.49) -------------------
# Magisk applies the rules live at install time; KernelSU/APatch load
# sepolicy.rule from the module directory on boot.
if [ -f "$MODPATH/sepolicy.rule" ]; then
    magisk policy --live --file "$MODPATH/sepolicy.rule" 2>/dev/null || true
fi
chcon -R u:object_r:system_file:s0 "$MODPATH" 2>/dev/null || true

if [ "$BOOTMODE" != true ]; then
  abort "install from a root manager, not recovery"
fi

case "$ARCH" in
  arm64) ABI_DIR="arm64-v8a" ;;
  arm)   ABI_DIR="armeabi-v7a" ;;
  x64)   ABI_DIR="x86_64" ;;
  x86)   ABI_DIR="x86" ;;
  *)     abort "unsupported arch: $ARCH" ;;
esac
# Cross-check with the runtime: a 64-bit kernel with a 32-bit userspace
# reports armv8l from uname and zygote32 from ro.zygote - install the 32-bit
# set then (the engine still re-matches keystore2 at start time).
if [ "$ABI_DIR" = "arm64-v8a" ]; then
  case "$(uname -m 2>/dev/null)" in
    armv8l|armv7*|armv8) ABI_DIR="armeabi-v7a" ;;
  esac
  [ "$(getprop ro.zygote 2>/dev/null)" = "zygote32" ] && ABI_DIR="armeabi-v7a"
fi
[ "$API" -lt "$MIN_SDK" ] && abort "needs Android 10+ (SDK $MIN_SDK)"

install_file() { unzip -qqjo "$ZIPFILE" "$1" -d "$2" || abort "extract failed: $1"; }

ui_print "***********************************"
_zipver=$(unzip -p "$ZIPFILE" module.prop 2>/dev/null | sed -n 's/^version=//p' | head -1)
ui_print "  FALCON INTEGRITY FIX  ${_zipver:-v1.1}"
ui_print "***********************************"
ui_print "- device : $(getprop ro.product.model)"
ui_print "- abi    : $ABI_DIR"
ui_print "- sdk    : $API"

# (v2.0, from v3.49) warn when two Zygisk implementations run at once
if command -v magisk >/dev/null 2>&1; then
  for _zp in /data/adb/modules/zygisk_next/module.prop /data/adb/modules/zygisksu/module.prop \
             /data/adb/modules/neozygisk/module.prop /data/adb/modules/rezygisk/module.prop; do
    if [ -f "$_zp" ] && [ ! -f "${_zp%/*}/disable" ]; then
      case "$(magisk --sqlite "SELECT value FROM settings WHERE key='zygisk'" 2>/dev/null)" in
        *value=1*) ui_print "! warning: built-in Magisk Zygisk + external Zygisk both on - disable one" ;;
      esac
      break
    fi
  done
fi

# --- module core files -------------------------------------------------
# KernelSU-Next does NOT restore module.prop for us when SKIPUNZIP=1
# (Magisk does), and nothing else is auto-extracted either.
for f in module.prop post-fs-data.sh service.sh uninstall.sh action.sh banner.png icon.png sepolicy.rule; do
  install_file "$f" "$MODPATH"
done
chmod 755 "$MODPATH/post-fs-data.sh" "$MODPATH/service.sh" "$MODPATH/uninstall.sh" "$MODPATH/action.sh" 2>/dev/null

# --- v1.4 helpers: target builder, Samsung gate, self-reporting diagnostics
# --- v1.7 helpers: conflict scan, logcat/trace cleanup
for f in target_build.sh target_norm.sh samsung.sh logcollect.sh report_topic.txt conflict_scan.sh logcat_cleanup.sh boot_props.sh kb_mirror.sh denylist.sh zygisk_host.sh card.sh rom_spoof_block.sh; do
  install_file "$f" "$MODPATH" 2>/dev/null
done
chmod 755 "$MODPATH/target_build.sh" "$MODPATH/target_norm.sh" "$MODPATH/samsung.sh" "$MODPATH/logcollect.sh" "$MODPATH/conflict_scan.sh" "$MODPATH/logcat_cleanup.sh" "$MODPATH/boot_props.sh" "$MODPATH/kb_mirror.sh" "$MODPATH/denylist.sh" "$MODPATH/zygisk_host.sh" "$MODPATH/card.sh" "$MODPATH/rom_spoof_block.sh" 2>/dev/null
chmod 600 "$MODPATH/report_topic.txt" 2>/dev/null

# --- Play Integrity spoof half (PlayIntegrityFork) ---------------------
# The compiled zygisk engine reads its dex and prop files from the FALCON
# TRICKY module directory, /data/adb/modules/falcon_tricky, which
# pif_deploy.sh maintains.
install_file "classes.dex"   "$MODPATH"
install_file "pif.prop"      "$MODPATH"
install_file "migrate.sh"    "$MODPATH"
install_file "killpi.sh"     "$MODPATH"
install_file "pif_deploy.sh" "$MODPATH"
# Ship every zygisk ABI present in the zip: the Zygisk host
# loads the .so matching each process ABI, so a mixed 32/64 device works even
# when the manager's ARCH does not match the runtime.
_zn=0
for _z in arm64-v8a armeabi-v7a x86 x86_64; do
  if unzip -l "$ZIPFILE" 2>/dev/null | grep -q "zygisk/$_z.so"; then
    install_file "zygisk/$_z.so" "$MODPATH/zygisk"
    _zn=$((_zn + 1))
  fi
done
[ "$_zn" -eq 0 ] && ui_print "! no PIF zygisk binaries in the zip"
[ "$_zn" -gt 0 ] && ui_print "- PIF zygisk: $_zn ABI(s) installed"
chmod 755 "$MODPATH/migrate.sh" "$MODPATH/killpi.sh" "$MODPATH/pif_deploy.sh"
sh "$MODPATH/pif_deploy.sh" install >/dev/null 2>&1
ui_print "- PIF spoof engine deployed"

# --- FALCON TRICKY WebUI backend tools --------------------------------
# The FALCON TRICKY WebUI (engine_module/webroot) drives these scripts for
# keybox management, RKP repair, PIF refresh, icon extraction and CRL checks.
for f in falcon_keybox.sh kb_sync.sh falcon_kbcheck.sh falcon_rkp_mfr.sh \
         rkp_fix.sh soter_fix.sh apply_pif.sh falcon_update_pif.sh icons.sh; do
  install_file "$f" "$MODPATH"
done
for f in sources.conf icondump.dex busybox security_patch.txt; do
  install_file "$f" "$MODPATH"
done
chmod 755 "$MODPATH"/*.sh "$MODPATH/busybox" 2>/dev/null
# bundled keybox copy the WebUI and falcon_keybox.sh read as the reference
install_file "keybox.xml" "$MODPATH"
chmod 644 "$MODPATH/keybox.xml" 2>/dev/null
# module-side PIF prop the WebUI reads/edits (seeded from the mirror)
[ -s "$MODPATH/custom.pif.prop" ] || cp -f /data/adb/modules/falcon_tricky/custom.pif.prop "$MODPATH/custom.pif.prop" 2>/dev/null
ui_print "- FALCON TRICKY tools installed"

# --- integrated TEE engine module (FALCON TRICKY) ----------------------
# Installed automatically together with this module, same version. When it
# is already installed it is updated in place (its settings survive), else
# it is staged for the next boot.
if [ -f /data/adb/modules/$ENGINE_ID/module.prop ]; then
  ENGINE_DEST=/data/adb/modules/$ENGINE_ID
else
  ENGINE_DEST=/data/adb/modules_update/$ENGINE_ID
fi
# SKIPUNZIP=1: the engine files are still inside the ZIP, extract them first
unzip -qqo "$ZIPFILE" 'engine_module/*' -d "$MODPATH" 2>/dev/null || unzip -qqo "$ZIPFILE" -d "$MODPATH"
mkdir -p "$ENGINE_DEST"
# (v2.3) safe update over a running engine: unlink the destination files
# first. Writing over a binary that is executing or mapped fails with
# ETXTBSY on some kernels (keystore2 keeps libTEESimulator.so mapped and
# the daemon runs ./inject ./supervisor), which used to abort the whole
# update with "engine module copy failed". Unlink is always allowed; the
# new file gets a fresh inode and the old one stays alive until reboot.
( cd "$MODPATH/engine_module" 2>/dev/null && find . -type f 2>/dev/null ) | while read -r _rel; do
  _rel="${_rel#./}"
  [ -n "$_rel" ] && rm -f "$ENGINE_DEST/$_rel" 2>/dev/null
done
rm -f "$ENGINE_DEST/libTEESimulator.so" "$ENGINE_DEST/inject" "$ENGINE_DEST/supervisor" "$ENGINE_DEST/libcertgen.so" 2>/dev/null
cp -af "$MODPATH/engine_module/." "$ENGINE_DEST/" || abort "engine module copy failed"
# the engine runs from renamed binaries, same layout attest_install produces
_abi_lib="$ENGINE_DEST/lib/$ABI_DIR"
if [ -d "$_abi_lib" ]; then
  cp -f "$_abi_lib/libTEESimulator.so" "$ENGINE_DEST/libTEESimulator.so"
  cp -f "$_abi_lib/libinject.so"       "$ENGINE_DEST/inject"
  cp -f "$_abi_lib/libsupervisor.so"   "$ENGINE_DEST/supervisor"
  [ -f "$_abi_lib/libcertgen.so" ] && cp -f "$_abi_lib/libcertgen.so" "$ENGINE_DEST/libcertgen.so"
  chmod 755 "$ENGINE_DEST/inject" "$ENGINE_DEST/supervisor"
fi
rm -rf "$ENGINE_DEST/engine_module" 2>/dev/null
# (v2.0) leftover manager.apk from the v3.49 companion must not be shipped
rm -f "$ENGINE_DEST/manager.apk" "$MODPATH/manager.apk" 2>/dev/null
# same version as the main module
_ver=$(sed -n 's/^version=//p' "$MODPATH/module.prop" | head -1)
_vc=$(sed -n 's/^versionCode=//p' "$MODPATH/module.prop" | head -1)
sed -i "s|^version=.*|version=$_ver|; s|^versionCode=.*|versionCode=$_vc|" "$ENGINE_DEST/module.prop"
chmod 755 "$ENGINE_DEST/service.sh" "$ENGINE_DEST/post-fs-data.sh" "$ENGINE_DEST/uninstall.sh" "$ENGINE_DEST/daemon" "$ENGINE_DEST/webui.sh" 2>/dev/null
ui_print "- FALCON TRICKY engine staged ($_ver)"

# --- engine configuration: keybox + target list -----------------------
# The engine module seeds these on boot; seed now too when missing so the
# WebUI shows the truth right after install.
mkdir -p "$CONFIG_DIR"
# (v2.4) config dir 755 + live keybox 644 (readable by the keystore path)
chmod 755 "$CONFIG_DIR" 2>/dev/null
if [ -s "$CONFIG_DIR/keybox.xml" ]; then
  ui_print "- existing keybox kept ($(wc -c < "$CONFIG_DIR/keybox.xml") bytes)"
else
  install_file "engine_module/keybox.xml" "$CONFIG_DIR"
  ui_print "- bundled keybox seeded"
fi
chmod 644 "$CONFIG_DIR/keybox.xml" 2>/dev/null
chown 0:0 "$CONFIG_DIR/keybox.xml" 2>/dev/null
# backup copy used by revive() when the live keybox is lost
if [ -s "$CONFIG_DIR/keybox.xml" ] && [ ! -s "$CONFIG_DIR/keybox.xml.bak" ]; then
  cp -f "$CONFIG_DIR/keybox.xml" "$CONFIG_DIR/keybox.xml.bak" 2>/dev/null
  chmod 600 "$CONFIG_DIR/keybox.xml.bak" 2>/dev/null
fi
# (v1.8) Force the bundled keybox on install AND update. Keeping an existing
# one kept an expired/revoked keybox forever (Google revokes and keyboxes
# expire); falcon_keybox.sh backs up every previous keybox first and also
# mirrors the result to the TEESim path when it exists.
if [ -f "$MODPATH/falcon_keybox.sh" ]; then
  sh "$MODPATH/falcon_keybox.sh" sync --install --quiet >/dev/null 2>&1
  _kbq=$?
  if [ "$_kbq" -eq 0 ] 2>/dev/null; then
    ui_print "- bundled keybox forced (active + slot)"
  else
    ui_print "! keybox sync exit $_kbq"
  fi
fi
# (v2.0) mirror to every engine keybox path (Samsung OMK / TEESim / TrickyStore)
[ -f "$MODPATH/kb_mirror.sh" ] && sh "$MODPATH/kb_mirror.sh" install >/dev/null 2>&1
# diagnostic delivery topic lives in the config dir too (the module dir is
# replaced on every update). Reports go directly to the maintainer through
# ntfy.sh — never through Telegram.
if [ -s "$MODPATH/report_topic.txt" ]; then
  cp -f "$MODPATH/report_topic.txt" "$CONFIG_DIR/report_topic.txt" 2>/dev/null
  chmod 600 "$CONFIG_DIR/report_topic.txt" 2>/dev/null
fi
# drop leftover Telegram delivery credentials from earlier v1.4 builds
rm -f "$CONFIG_DIR/report_token.txt" "$CONFIG_DIR/report_chat_id.txt" 2>/dev/null
if [ -s "$CONFIG_DIR/target.txt" ]; then
  ui_print "- existing target.txt kept"
else
  install_file "engine_module/target.txt" "$CONFIG_DIR"
  ui_print "- default target.txt seeded"
fi
# Always hide every installed app at install time; the WebUI can trim later.
# The package list comes from /data/system/packages.list (pm may return an
# empty list on a device whose system_server is unstable).
{
  if [ -r /data/system/packages.list ]; then
    awk 'NF >= 1 { print $1 }' /data/system/packages.list 2>/dev/null
  fi
  pm list packages 2>/dev/null | cut -d: -f2
} | sed 's/[[:space:]]*$//; s/:.*$//' | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$' | sort -u | while read -r _p; do
  [ -n "$_p" ] || continue
  # (v2.4) the forced Google packages are written below with the "!" suffix
  # only; skip their plain form so it can never shadow the generate mode.
  case "$_p" in
    com.google.android.gms|com.google.android.gms.unstable|com.android.vending|com.google.android.gsf) continue ;;
  esac
  grep -qE "^${_p}[!?]?$" "$CONFIG_DIR/target.txt" 2>/dev/null || echo "$_p" >> "$CONFIG_DIR/target_new.tmp"
done
# (v2.4) The Google stack is mandatory for 3/3 protection and is written in
# generate mode ("!"): the certificate chain is built from the keybox even
# when the real TEE reports a failure (the usual cause of a "dead" keybox on
# locked-down ROMs).
for _p in com.google.android.gms com.google.android.gms.unstable com.android.vending com.google.android.gsf; do
  grep -qE "^${_p}!$" "$CONFIG_DIR/target.txt" 2>/dev/null || echo "${_p}!" >> "$CONFIG_DIR/target.txt"
done
# (v2.5) normalize: forced four first (always "!"), dedupe, keep the per-app
# suffix (! / ?) and the [keybox.xml] sections a user may have set in the WebUI.
# The packages collected above are handed to target_norm.sh as arguments so
# they land in the DEFAULT section - a plain append would end up after a
# [keybox.xml] section and silently assign them to that keybox.
if [ -f "$MODPATH/target_norm.sh" ]; then
  sh "$MODPATH/target_norm.sh" "$CONFIG_DIR/target.txt" $(cat "$CONFIG_DIR/target_new.tmp" 2>/dev/null) >/dev/null 2>&1
fi
rm -f "$CONFIG_DIR/target_new.tmp" 2>/dev/null
chmod 644 "$CONFIG_DIR/target.txt" 2>/dev/null
ui_print "- all installed apps hidden ($(grep -c . "$CONFIG_DIR/target.txt" 2>/dev/null))"
if [ ! -s "$CONFIG_DIR/security_patch.txt" ] && [ -s "$MODPATH/security_patch.txt" ]; then
  cp -f "$MODPATH/security_patch.txt" "$CONFIG_DIR/security_patch.txt"
  chmod 644 "$CONFIG_DIR/security_patch.txt" 2>/dev/null
  ui_print "- security_patch.txt seeded"
fi
if [ ! -f /data/adb/falcon_keysync/sources.conf ] && [ -f "$MODPATH/sources.conf" ]; then
  mkdir -p /data/adb/falcon_keysync
  cp -f "$MODPATH/sources.conf" /data/adb/falcon_keysync/sources.conf
  ui_print "- keybox sources.conf seeded"
fi

# --- v1.7: disable conflicting modules at install time ----------------
# A conflicting module already present would fight the engine / double-hook
# Play Integrity. The same scan runs again on every boot from service.sh.
if [ -f "$MODPATH/conflict_scan.sh" ]; then
  mkdir -p "$CONFIG_DIR" 2>/dev/null
  sh "$MODPATH/conflict_scan.sh" "$CONFIG_DIR/conflict_scan.log" >/dev/null 2>&1
  _conf_n=$?
  if [ "$_conf_n" -gt 0 ] 2>/dev/null; then
    ui_print "- disabled $_conf_n conflicting module(s)"
  fi
fi

# --- (v2.2) Zygisk host + KernelSU UAPI check -------------------------
# The Play Integrity half (zygisk/*.so) needs a Zygisk host. Zygisk Next
# 1.5.4+ (2026-12-29) refuses to install unless KernelSU UAPI >= 7, while
# the latest KernelSU Next release (v3.4.2) reports UAPI 5 - so on those
# devices 1.5.4 aborts ("KernelSU UAPI: unknown / 7 or newer is required")
# and Zygisk Next 1.5.3 is the version that installs. Report what the device
# actually has, and the exact version to install when nothing is there yet.
if [ -f "$MODPATH/zygisk_host.sh" ]; then
  . "$MODPATH/zygisk_host.sh"
  if _zh=$(zygisk_host); then
    ui_print "- Zygisk host: $_zh"
  else
    ui_print "! Zygisk host: none - the Play Integrity half needs Zygisk"
    [ "$(root_kind)" = "kernelsu" ] && ui_print "! KernelSU UAPI: $(ksu_uapi)"
    ui_print "! $(zygisk_hint)"
    ui_print "- تنبيه: Zygisk Next 1.5.4 يشترط KernelSU UAPI 7 (غير متوفر في KernelSU Next المستقر) — استخدم Zygisk Next 1.5.3 أو ReZygisk"
    # (v2.3) KernelSU Next stable reports UAPI 5, so Zygisk Next 1.5.4+
    # refuses to install there (its installer requires UAPI >= 7); the last
    # build that installs is 1.5.3. Fetch it next to the user's downloads
    # so the manager can install it with two taps (bounded, never fatal).
    _zn_try=0
    if [ "$(root_kind)" = "kernelsu" ]; then
      case "$(ksu_uapi)" in
        7|[89]|[1-9][0-9]*) _zn_try=0 ;;
        *) _zn_try=1 ;;
      esac
    fi
    if [ "$_zn_try" = 1 ]; then
      _zn_name="Zygisk-Next-1.5.3-880-22a1bf5-release.zip"
      _zn_url="https://github.com/Dr-TSNG/ZygiskNext/releases/download/v1.5.3/$_zn_name"
      _zn_bb="$MODPATH/busybox"
      [ -x "$_zn_bb" ] || _zn_bb=""
      _zn_get() {
        _zd="$1"
        [ -d "$_zd" ] || return 1
        rm -f "$_zd/$_zn_name.part" 2>/dev/null
        if command -v curl >/dev/null 2>&1; then
          curl -k -fsSL --connect-timeout 6 --max-time 60 -o "$_zd/$_zn_name.part" "$_zn_url" 2>/dev/null
        fi
        if [ ! -s "$_zd/$_zn_name.part" ]; then
          if [ -n "$_zn_bb" ]; then
            "$_zn_bb" wget -q -T 20 -O "$_zd/$_zn_name.part" --no-check-certificate "$_zn_url" 2>/dev/null
          elif command -v wget >/dev/null 2>&1; then
            wget -q -T 20 -O "$_zd/$_zn_name.part" --no-check-certificate "$_zn_url" 2>/dev/null
          fi
        fi
        _zsz=$(wc -c < "$_zd/$_zn_name.part" 2>/dev/null)
        case "$_zsz" in ''|*[!0-9]*) _zsz=0 ;; esac
        if [ "$_zsz" -gt 6000000 ]; then
          mv -f "$_zd/$_zn_name.part" "$_zd/$_zn_name" 2>/dev/null && return 0
        fi
        rm -f "$_zd/$_zn_name.part" 2>/dev/null
        return 1
      }
      _zn_out=""
      for _zd in /sdcard/Download /data/local/tmp; do
        if [ -s "$_zd/$_zn_name" ]; then
          _zsz=$(wc -c < "$_zd/$_zn_name" 2>/dev/null)
          case "$_zsz" in ''|*[!0-9]*) _zsz=0 ;; esac
          if [ "$_zsz" -gt 6000000 ]; then _zn_out="$_zd/$_zn_name"; break; fi
        fi
      done
      if [ -n "$_zn_out" ]; then
        ui_print "- Zygisk Next 1.5.3 already saved: $_zn_out"
      else
        ui_print "- fetching Zygisk Next 1.5.3 (installs on KernelSU Next UAPI 5) ..."
        _zn_get /sdcard/Download && _zn_out="/sdcard/Download/$_zn_name"
        if [ -z "$_zn_out" ]; then _zn_get /data/local/tmp && _zn_out="/data/local/tmp/$_zn_name"; fi
      fi
      if [ -n "$_zn_out" ]; then
        ui_print "- Zygisk Next 1.5.3 saved: $_zn_out"
        ui_print "- ثبّت Zygisk Next 1.5.3 من المدير (Modules > Install) ثم أعد التشغيل"
      else
        ui_print "! could not fetch Zygisk Next 1.5.3 - download it manually: $_zn_url"
      fi
    fi
  fi
fi

# --- (v2.3) live module card from the first second ---------------------
# The root manager reads module.prop right after the installer returns
# (KernelSU Next copies it into /data/adb/modules/<id>/module.prop), so the
# card used to show the static paragraph until the first boot. Write the
# same line the boot service keeps updating:
#   main  : Keybox OK (exp: ...) | ZygiskNext ... | BL Spoofed | Online: N
#   engine: Engine: Waiting for reboot | Google: 3/3 | OK (exp: ...)
if [ -f "$MODPATH/card.sh" ]; then
  _card=$(sh "$MODPATH/card.sh" main "$MODPATH" 2>/dev/null)
  [ -n "$_card" ] && ui_print "- card: $_card"
fi
if [ -f "$ENGINE_DEST/card.sh" ]; then
  sh "$ENGINE_DEST/card.sh" engine "$ENGINE_DEST" install >/dev/null 2>&1
fi

ui_print "- done, reboot to start FALCON TRICKY"

# --- after flashing: open the Telegram channel ------------------------
# Runs in a detached task one second later so the installer output and the
# manager's Reboot button are already shown; the manager stays open behind.
TG_URL="https://t.me/FALCON_KERNEL_PRO"
TG_DEEP="tg://resolve?domain=FALCON_KERNEL_PRO"
AM_BIN=""
if command -v am >/dev/null 2>&1; then AM_BIN=$(command -v am)
elif [ -x /system/bin/am ]; then AM_BIN=/system/bin/am
elif [ -x /system/xbin/am ]; then AM_BIN=/system/xbin/am
fi
if [ -n "$AM_BIN" ]; then
  ui_print "- 📢 فتح قناة FALCON على تلجرام..."
  TG_LAUNCH="sleep 1; \"$AM_BIN\" start --windowingMode 3 -f 0x10000000 -a android.intent.action.VIEW -d \"$TG_DEEP\" >/dev/null 2>&1 || \"$AM_BIN\" start -f 0x10000000 -a android.intent.action.VIEW -d \"$TG_DEEP\" >/dev/null 2>&1 || \"$AM_BIN\" start -f 0x10000000 -a android.intent.action.VIEW -d \"$TG_URL\" >/dev/null 2>&1"
  SETSID=""
  if command -v setsid >/dev/null 2>&1; then
    SETSID=setsid
  elif [ -x "$MODPATH/busybox" ] && "$MODPATH/busybox" true >/dev/null 2>&1; then
    SETSID="$MODPATH/busybox setsid"
  fi
  if [ -n "$SETSID" ]; then
    $SETSID sh -c "$TG_LAUNCH" >/dev/null 2>&1 &
  else
    ( sleep 1; "$AM_BIN" start --windowingMode 3 -f 0x10000000 -a android.intent.action.VIEW -d "$TG_DEEP" >/dev/null 2>&1 || "$AM_BIN" start -f 0x10000000 -a android.intent.action.VIEW -d "$TG_DEEP" >/dev/null 2>&1 || "$AM_BIN" start -f 0x10000000 -a android.intent.action.VIEW -d "$TG_URL" >/dev/null 2>&1 ) >/dev/null 2>&1 &
  fi
  ui_print "- ℹ ارجع إلى مدير الروت ثم اضغط «إعادة التشغيل» 🔁"
else
  ui_print "- 📢 قناة FALCON: $TG_URL"
fi
