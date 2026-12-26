#!/system/bin/sh
# FALCON INTEGRITY FIX - service (main module).
# The TEE engine runs from its own module (FALCON TRICKY); this half keeps
# the PIF spoof applied, the target list in sync and the FALCON TRICKY WebUI
# data (online counter, keybox slots) fresh.
MODDIR="${0%/*}"
[ -d "$MODDIR" ] || MODDIR="/data/adb/modules/falcon_integrity_fix"
cd "$MODDIR" 2>/dev/null || true

# --- v1.7: conflict re-scan on every boot ------------------------------
# A user can install a conflicting module after this one; disable it at once
# so the TEE engine and the PIF hooks are never double-hooked.
if [ -f "$MODDIR/conflict_scan.sh" ]; then
  mkdir -p /data/adb/falcon 2>/dev/null
  MODPATH="$MODDIR" sh "$MODDIR/conflict_scan.sh" /data/adb/falcon/conflict_scan.log >/dev/null 2>&1
  _conf_n=$?
  if [ "$_conf_n" -gt 0 ] 2>/dev/null; then
    log -t FALCON-TRICKY "[service] disabled $_conf_n conflicting module(s) at boot"
  fi
fi

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done

# --- (v2.0) Samsung-tested late-boot fixes (from v3.49) ------------------
# Re-applies warranty / bootloader / verified-boot props after OEM ROMs
# overwrite them post-fs-data, applies the live SELinux policy on Magisk,
# compacts stale property values and mirrors the keybox to all engine paths
# (store_falcon, teesim, tricky_store, /data/misc/keystore/omk).
(
  sleep 5
  [ -f "$MODDIR/boot_props.sh" ] && sh "$MODDIR/boot_props.sh" >/dev/null 2>&1
  [ -f "$MODDIR/kb_mirror.sh" ] && sh "$MODDIR/kb_mirror.sh" boot >/dev/null 2>&1
) &

# Apply the fingerprint and, only if something changed, restart the Google
# stack so it reloads it.
{
  sleep 10
  [ -f "$MODDIR/pif_deploy.sh" ] && sh "$MODDIR/pif_deploy.sh" boot
} &

# --- verified-boot hash (ro.boot.vbmeta.digest) -----------------------
# After an unlock the property reads 0000... and boot-hash detectors flag it.
# Resolve a real 64-hex digest: keep a valid existing value, else reuse our
# cached one, else hash the vbmeta partition (deterministic for THIS device,
# so it stays stable across boots). Deferred so it never delays boot.
{
  sleep 60
  _vb_ok() {
    case "$1" in ''|*[!0-9a-fA-F]*) return 1 ;; esac
    [ "${#1}" -eq 64 ] || return 1
    case "$1" in *[!0]*) return 0 ;; *) return 1 ;; esac
  }
  _vb_cur=$(getprop ro.boot.vbmeta.digest 2>/dev/null | tr 'A-F' 'a-f' | tr -d ' \t\r\n')
  if ! _vb_ok "$_vb_cur"; then
    _vb_h=$(cat /data/adb/falcon_vbmeta_digest 2>/dev/null | tr 'A-F' 'a-f' | tr -d ' \t\r\n')
    if ! _vb_ok "$_vb_h"; then
      _vb_h=""
      for _vb_p in /dev/block/by-name/vbmeta /dev/block/by-name/vbmeta_a /dev/block/by-name/vbmeta_b /dev/block/bootdevice/by-name/vbmeta; do
        if [ -e "$_vb_p" ]; then
          _vb_h=$(dd if="$_vb_p" bs=4096 count=16 2>/dev/null | sha256sum 2>/dev/null | cut -d' ' -f1)
          break
        fi
      done
    fi
    if _vb_ok "$_vb_h"; then
      printf '%s\n' "$_vb_h" > /data/adb/falcon_vbmeta_digest 2>/dev/null
      resetprop -n ro.boot.vbmeta.digest "$_vb_h" 2>/dev/null
      log -t FALCON-TRICKY "[service] vbmeta digest resolved: $(printf '%s' "$_vb_h" | cut -c1-16)..."
    fi
  fi
} &

# --- boot hooks for the FALCON TRICKY WebUI tools ---------------------
# Same order as the old module: keybox slot sync -> attestation manufacturer
# -> PIF gap fill -> RKP auto pass; then CRL check/fetch and icons separately
# so a slow network call never delays icon extraction.
(
  sleep 30
  [ -f "$MODDIR/falcon_keybox.sh" ] && sh "$MODDIR/falcon_keybox.sh" sync --boot >/dev/null 2>&1
  [ -f "$MODDIR/falcon_rkp_mfr.sh" ] && sh "$MODDIR/falcon_rkp_mfr.sh" boot >/dev/null 2>&1
  [ -f "$MODDIR/apply_pif.sh" ] && sh "$MODDIR/apply_pif.sh" auto >/dev/null 2>&1
  [ -f "$MODDIR/rkp_fix.sh" ] && sh "$MODDIR/rkp_fix.sh" auto >/dev/null 2>&1
) &
(
  sleep 40
  [ -f "$MODDIR/kb_sync.sh" ] && sh "$MODDIR/kb_sync.sh" --auto >/dev/null 2>&1
) &
(
  sleep 60
  [ -f "$MODDIR/icons.sh" ] && sh "$MODDIR/icons.sh" >/dev/null 2>&1
) &

# --- v1.7: hide recovery traces on shared storage ---------------------
# TWRP / OrangeFox / PBRP / PitchBlack leave well-known folders and marker
# files on /sdcard that integrity detectors inspect. Move non-empty folders
# under a hidden backup in /data/adb, drop empty ones and the dot markers.
(
  sleep 15
  for _rd in TWRP Fox OrangeFox PBRP PitchBlack Recovery; do
    _rt="/sdcard/$_rd"
    if [ -d "$_rt" ]; then
      if [ -n "$(ls -A "$_rt" 2>/dev/null)" ]; then
        mv "$_rt" "/data/adb/.recovery_backup_${_rd}" 2>/dev/null
      else
        rmdir "$_rt" 2>/dev/null
      fi
    fi
  done
  rm -f /sdcard/.twrps /sdcard/.foxs /sdcard/.pbrp 2>/dev/null
) &

# --- v1.7: logcat / ANR / tombstone cleanup ---------------------------
# Suppresses our log tags at the source and periodically scrubs our lines
# from ANR/tombstone files (self-daemonizes, runs every 30 min).
(
  sleep 20
  [ -f "$MODDIR/logcat_cleanup.sh" ] && MODPATH="$MODDIR" sh "$MODDIR/logcat_cleanup.sh" >/dev/null 2>&1
) &

# --- v1.7: first-boot automatic Action (once per install/update) ------
# One automatic Action pass on the first boot after install so a fresh
# install finishes verified without the user pressing [Action]. The marker
# lives in MODDIR (replaced on update), so a reinstall re-bootstraps while
# a plain reboot never repeats it.
if [ ! -f "$MODDIR/.bootstrapped" ]; then
  (
    sleep 90
    [ -f "$MODDIR/action.sh" ] && sh "$MODDIR/action.sh" >/dev/null 2>&1
    date +%s > "$MODDIR/.bootstrapped" 2>/dev/null
  ) &
fi

# --- 3. auto-hide newly installed apps (FALCON TRICKY toggle) ---------
(
  TARGET_FILE="/data/adb/store_falcon/target.txt"

  # Never delete or empty target.txt - it is required for the keybox to work
  # with Google services. Create it with the mandatory entries if missing.
  if [ ! -f "$TARGET_FILE" ]; then
    touch "$TARGET_FILE"
    chmod 644 "$TARGET_FILE" 2>/dev/null
  fi
  for P in com.google.android.gms com.google.android.gms.unstable com.android.vending; do
    grep -qx "$P" "$TARGET_FILE" 2>/dev/null || echo "$P" >> "$TARGET_FILE"
  done

  KNOWN_PACKAGES_FILE="/data/adb/falcon_known_packages.txt"
  AUTO_HIDE_FLAG="/data/adb/falcon/auto_hide_new"
  CURRENT_PACKAGES_FILE="/data/adb/falcon_current_packages.txt"
  AUTO_LOG="/data/adb/falcon/auto_hide.log"

  # The installed-package list: /data/system/packages.list is the on-disk
  # database and never depends on system_server; pm is merged in with a
  # timeout when it is healthy (on Samsung with Xposed modules pm often
  # returns an empty list, which used to leave the auto-hide blind).
  falcon_list_packages() {
    {
      if [ -r /data/system/packages.list ]; then
        awk 'NF >= 1 { print $1 }' /data/system/packages.list 2>/dev/null
      fi
      if command -v timeout >/dev/null 2>&1; then
        timeout 5 pm list packages 2>/dev/null | cut -d: -f2
      else
        pm list packages 2>/dev/null | cut -d: -f2
      fi
    } | sed 's/[[:space:]]*$//; s/:.*$//' \
      | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$' | sort -u
  }

  falcon_log_auto() {
    [ -n "$1" ] || return 0
    mkdir -p /data/adb/falcon 2>/dev/null
    echo "$(date '+%Y-%m-%d %H:%M:%S') ✅ إخفاء تلقائي: $1" >> "$AUTO_LOG" 2>/dev/null
    falcon_log_lines=$(wc -l < "$AUTO_LOG" 2>/dev/null)
    case "$falcon_log_lines" in ''|*[!0-9]*) falcon_log_lines=0 ;; esac
    if [ "$falcon_log_lines" -gt 400 ]; then
      tail -n 200 "$AUTO_LOG" > "$AUTO_LOG.tmp" 2>/dev/null && mv -f "$AUTO_LOG.tmp" "$AUTO_LOG" 2>/dev/null
    fi
  }

  # The hide-new-apps switch is enforced on: the WebUI toggle cannot turn it
  # off, and the three Google packages are re-added on every pass (3/3).
  if [ -f "$AUTO_HIDE_FLAG" ] && [ "$(cat "$AUTO_HIDE_FLAG" 2>/dev/null)" = "off" ]; then
    rm -f "$AUTO_HIDE_FLAG" 2>/dev/null
  fi
  falcon_ensure_google() {
    for P in com.google.android.gms com.google.android.gms.unstable com.android.vending; do
      grep -qx "$P" "$TARGET_FILE" 2>/dev/null || echo "$P" >> "$TARGET_FILE"
    done
  }

  # First boot after install: remember the installed set and hide it all,
  # then only newly installed packages are added.
  if [ ! -f "$KNOWN_PACKAGES_FILE" ]; then
    falcon_list_packages > "$KNOWN_PACKAGES_FILE" 2>/dev/null
    if [ -s "$KNOWN_PACKAGES_FILE" ]; then
      while read -r P; do
        [ -z "$P" ] && continue
        if ! grep -qx "$P" "$TARGET_FILE" 2>/dev/null; then
          echo "$P" >> "$TARGET_FILE"
        fi
      done < "$KNOWN_PACKAGES_FILE"
    fi
  else
    falcon_list_packages > "$CURRENT_PACKAGES_FILE" 2>/dev/null
    if [ -s "$CURRENT_PACKAGES_FILE" ]; then
      comm -13 "$KNOWN_PACKAGES_FILE" "$CURRENT_PACKAGES_FILE" 2>/dev/null | while read -r P; do
        [ -z "$P" ] && continue
        if ! grep -qx "$P" "$TARGET_FILE" 2>/dev/null; then
          echo "$P" >> "$TARGET_FILE"
          falcon_log_auto "$P"
        fi
      done
      cp -f "$CURRENT_PACKAGES_FILE" "$KNOWN_PACKAGES_FILE" 2>/dev/null
    fi
    rm -f "$CURRENT_PACKAGES_FILE" 2>/dev/null
  fi
  falcon_ensure_google

  # Merge duplicates into a module-private temp file (TrickyStore cleanup
  # never touches *.falcon_merge).
  sort -u "$TARGET_FILE" > "$TARGET_FILE.falcon_merge" 2>/dev/null
  if [ -s "$TARGET_FILE.falcon_merge" ]; then
    mv -f "$TARGET_FILE.falcon_merge" "$TARGET_FILE"
  else
    rm -f "$TARGET_FILE.falcon_merge" 2>/dev/null
  fi
  chmod 644 "$TARGET_FILE" 2>/dev/null

  # Keep watching for newly installed apps.
  while true; do
    sleep 10
    rm -f /data/adb/store_falcon/target.txt.bak 2>/dev/null
    rm -f /data/adb/store_falcon/*.falcon_merge 2>/dev/null
    falcon_list_packages > "$CURRENT_PACKAGES_FILE" 2>/dev/null
    if [ ! -s "$KNOWN_PACKAGES_FILE" ] && [ -s "$CURRENT_PACKAGES_FILE" ]; then
      cp -f "$CURRENT_PACKAGES_FILE" "$KNOWN_PACKAGES_FILE" 2>/dev/null
    fi
    if [ -s "$CURRENT_PACKAGES_FILE" ]; then
      NEW_PACKAGES=$(comm -13 "$KNOWN_PACKAGES_FILE" "$CURRENT_PACKAGES_FILE" 2>/dev/null)
      if [ -n "$NEW_PACKAGES" ]; then
        for pkg in $NEW_PACKAGES; do
          if ! grep -qx "$pkg" "$TARGET_FILE" 2>/dev/null; then
            echo "$pkg" >> "$TARGET_FILE"
            falcon_log_auto "$pkg"
          fi
        done
        chmod 644 "$TARGET_FILE" 2>/dev/null
      fi
      cp -f "$CURRENT_PACKAGES_FILE" "$KNOWN_PACKAGES_FILE" 2>/dev/null
    fi
    falcon_ensure_google
    rm -f "$CURRENT_PACKAGES_FILE" 2>/dev/null
  done
) &

# --- 4. online user counter (shown in the FALCON TRICKY WebUI) --------
SERVER_URL="${FALCON_COUNTER_URL:-https://falcon-counter-server.ahmedsibero199847-0ba.workers.dev}"
COUNT_CACHE_FILE="/data/adb/falcon_online_count"
[ -f "$COUNT_CACHE_FILE" ] || printf '%s\n' "0" > "$COUNT_CACHE_FILE"

DEVICE_ID_FILE="/data/adb/falcon_device_id"
if [ ! -s "$DEVICE_ID_FILE" ]; then
  cat /proc/sys/kernel/random/uuid > "$DEVICE_ID_FILE" 2>/dev/null || \
    echo "dev_$(date +%s)_$RANDOM" > "$DEVICE_ID_FILE"
fi
DEVICE_ID=$(head -n 1 "$DEVICE_ID_FILE" 2>/dev/null | tr -d ' \t\r\n')
[ -n "$DEVICE_ID" ] || DEVICE_ID="dev_$(date +%s)_$RANDOM"

FALCON_BB=""
_bb="$MODDIR/busybox"
if [ -f "$_bb" ]; then
  [ -x "$_bb" ] || chmod 755 "$_bb" 2>/dev/null
  "$_bb" true >/dev/null 2>&1 && FALCON_BB="$_bb"
fi
if [ -z "$FALCON_BB" ]; then
  for _bb in /data/adb/ksu/bin/busybox /data/adb/ksud/bin/busybox \
             /data/adb/magisk/busybox /data/adb/ap/bin/busybox \
             /data/adb/modules/busybox-ndk/system/*/busybox; do
    if [ -x "$_bb" ] && "$_bb" true >/dev/null 2>&1; then
      FALCON_BB="$_bb"
      break
    fi
  done
fi

falcon_ping() {
  _url="$1"
  _json="$2"
  _out=""
  if command -v curl >/dev/null 2>&1; then
    _out=$(curl -k -fsS --connect-timeout 3 --max-time 6 \
      -H "Content-Type: application/json" \
      -H "Cache-Control: no-cache" \
      -X POST -d "$_json" "$_url" 2>/dev/null)
    [ -n "$_out" ] && { printf '%s' "$_out"; return 0; }
  fi
  if [ -n "$FALCON_BB" ]; then
    _out=$("$FALCON_BB" wget -q -O - -T 6 --no-check-certificate \
      --header="Content-Type: application/json" \
      --post-data="$_json" "$_url" 2>/dev/null)
    [ -n "$_out" ] && { printf '%s' "$_out"; return 0; }
  fi
  if command -v wget >/dev/null 2>&1; then
    _out=$(wget -q -O - -T 6 --no-check-certificate \
      --header="Content-Type: application/json" \
      --post-data="$_json" "$_url" 2>/dev/null)
  fi
  printf '%s' "$_out"
}

falcon_parse_count() {
  printf '%s' "$1" | tr -d '[:space:]' | \
    sed -n 's/.*"onlineUsers"[^0-9]*\([0-9][0-9]*\).*/\1/p' | \
    head -n 1
}

(
  while true; do
    TS=$(date +%s 2>/dev/null || echo "$RANDOM")
    PING_URL="${SERVER_URL}/ping?t=${TS}"
    RESPONSE=$(falcon_ping "$PING_URL" "{\"deviceId\":\"$DEVICE_ID\"}")
    FETCHED_COUNT=$(falcon_parse_count "$RESPONSE")
    case "$FETCHED_COUNT" in
      ''|*[!0-9]*) ;; # temporary failure: keep the last good value
      *)
        if [ "$FETCHED_COUNT" -ge 0 ] 2>/dev/null && [ "$FETCHED_COUNT" -le 999999 ] 2>/dev/null; then
          printf '%s\n' "$FETCHED_COUNT" > "$COUNT_CACHE_FILE"
        fi
        ;;
    esac
    sleep $((28 + ($$ % 5)))
  done
) &

# --- 5. live module card (same format as the old FALCON INTEGRITY FIX) --
# Keybox state + expiry | Zygisk engine | bootloader spoof | online users.
(
  sleep 25
  MODULE_PROP="$MODDIR/module.prop"
  while true; do
    # Zygisk implementation (+ version when the module declares one)
    ZYGISK_IMPL=""
    for _z in "zygisk_next:ZygiskNext" "zygisksu:ZygiskNext" "neozygisk:NeoZygisk" \
              "rezygisk:ReZygisk" "BreZygisk:BreZygisk" "brezygisk:BreZygisk"; do
      _zdir="/data/adb/modules/${_z%%:*}"
      if [ -f "$_zdir/module.prop" ] && [ ! -f "$_zdir/disable" ]; then
        _zver=$(sed -n 's/^version=//p' "$_zdir/module.prop" 2>/dev/null | head -1 | awk '{print $1}')
        ZYGISK_IMPL="${_z#*:}${_zver:+ $_zver}"
        break
      fi
    done
    if [ -z "$ZYGISK_IMPL" ]; then
      if [ -n "$(pidof zygiskd neozygiskd rezygiskd brezygiskd 2>/dev/null)" ] || \
         [ -S /dev/socket/zygisk ] || [ -S /dev/socket/zygiskd ] || \
         [ -S /dev/socket/rezygisk ] || [ -S /dev/socket/rezygiskd ] || \
         [ -S /dev/socket/neozygiskd ]; then
        ZYGISK_IMPL="Zygisk"
      fi
    fi
    if [ -n "$ZYGISK_IMPL" ]; then ZYGISK_STATUS="🟢 $ZYGISK_IMPL"; else ZYGISK_STATUS="🔴 Zygisk Not Injecting"; fi

    # Bootloader spoof state (locked + hidden)
    if [ -s /data/adb/store_falcon/keybox.xml ] || [ -f /data/adb/store_falcon/target.txt ] || \
       [ "$(getprop ro.boot.verifiedbootstate 2>/dev/null)" = "green" ] || \
       [ "$(getprop ro.boot.flash.locked 2>/dev/null)" = "1" ]; then
      BL_STATUS="🟢 BL Spoofed"
    else
      BL_STATUS="🔴 BL Unspoofed"
    fi

    # Keybox state + expiry date
    _kba=$(head -n 1 /data/adb/falcon_keysync/kb_state 2>/dev/null | cut -d' ' -f1 | tr -d ' \t\r\n')
    _kbe=$(head -n 1 /data/adb/falcon_keysync/kb_alert 2>/dev/null | cut -d'|' -f2 | tr -d ' \t\r\n')
    case "$_kbe" in
      ''|unknown|UNKNOWN) _kbe=$(head -n 1 /data/adb/falcon_keysync/kb_expiry_cache 2>/dev/null | cut -d'|' -f1 | tr -d ' \t\r\n') ;;
    esac
    case "$_kbe" in
      ''|unknown|UNKNOWN) _kbe=$(tail -n 1 /data/adb/modules/falcon_tricky/kb_expiry.txt 2>/dev/null | tr -d ' \t\r\n') ;;
    esac
    case "$_kbe" in ''|unknown|UNKNOWN) _kbe="" ;; esac
    if [ -n "$_kbe" ]; then __KBEXP=" (exp: $_kbe)"; else __KBEXP=""; fi
    KB_TAG=""
    case "$_kba" in
      REVOKED*)  KB_TAG="🔴 Keybox Revoked${__KBEXP} | " ;;
      FAIL*)     KB_TAG="🟠 No Valid Keybox${__KBEXP} | " ;;
      EXPIRED*)  KB_TAG="⛔ Keybox Expired${__KBEXP} | " ;;
      EXPIRING*) KB_TAG="⏳ Keybox Expiring${__KBEXP} | " ;;
      *)
        if [ -n "$_kbe" ]; then
          KB_TAG="Keybox OK${__KBEXP} | "
        elif [ -s /data/adb/store_falcon/keybox.xml ]; then
          KB_TAG="Keybox OK | "
        fi
        ;;
    esac

    ONLINE_USERS=$(cat /data/adb/falcon_online_count 2>/dev/null || echo 0)
    NEW_DESC="${KB_TAG}${ZYGISK_STATUS} | ${BL_STATUS} | 👤 Online: ${ONLINE_USERS}"

    # Atomic write: skip when unchanged, sed to a private temp file, verify,
    # then mv (a half-written module.prop shows an empty card).
    _desc_new="description=$NEW_DESC"
    _desc_cur=$(grep '^description=' "$MODULE_PROP" 2>/dev/null | head -n 1)
    if [ -f "$MODULE_PROP" ] && [ "$_desc_cur" != "$_desc_new" ]; then
      _tmp="$MODULE_PROP.tmp.$$"
      _desc_repl=$(printf '%s' "$NEW_DESC" | sed 's/[\\&@]/\\&/g' 2>/dev/null)
      sed "s@^description=.*@description=$_desc_repl@" "$MODULE_PROP" > "$_tmp" 2>/dev/null
      if [ -s "$_tmp" ] && [ "$(head -c 3 "$_tmp" 2>/dev/null)" = "id=" ] && \
         grep -q '^description=' "$_tmp" 2>/dev/null; then
        chmod 644 "$_tmp" 2>/dev/null
        mv -f "$_tmp" "$MODULE_PROP" 2>/dev/null || rm -f "$_tmp" 2>/dev/null
      else
        rm -f "$_tmp" 2>/dev/null
      fi
    fi
    sleep 20
  done
) &

# --- 6. engine lifeline: if the FALCON TRICKY watchdog itself died -----
# Relaunches the engine service only when no engine process is alive, so a
# second engine can never be started (double keystore2 injection).
(
  while true; do
    sleep 60
    [ -f /data/adb/modules/falcon_tricky/service.sh ] || continue
    [ -z "$(pidof TEESimulator 2>/dev/null)" ] || continue
    [ -z "$(pidof supervisor 2>/dev/null)" ] || continue
    if ! ps -A -o ARGS 2>/dev/null | grep -q 'falcon_tricky/service.sh'; then
      log -t FALCON-TRICKY "engine watchdog missing - relaunching falcon_tricky service"
      ( cd /data/adb/modules/falcon_tricky && sh service.sh >/dev/null 2>&1 & )
    fi
  done
) &

# --- 7. first-boot report (v1.4) --------------------------------------
# One report 75 s after boot (the 6 h gate in logcollect.sh prevents
# repeats). Gives the maintainer the device state of every install.
(
  sleep 75
  [ -f "$MODDIR/logcollect.sh" ] && sh "$MODDIR/logcollect.sh" auto boot >/dev/null 2>&1
) &

# --- 8. target list health (v1.4) -------------------------------------
# On Samsung `pm list packages` returns an empty list while system_server is
# unstable, which used to leave target.txt empty (hidden 0, keybox 3/3 lost).
# Rebuild from /data/system/packages.list only when the list is broken;
# a user-trimmed list is never overwritten.
(
  sleep 15
  while true; do
    _tl=/data/adb/store_falcon/target.txt
    _need=0
    _cnt=$(grep -c . "$_tl" 2>/dev/null)
    case "$_cnt" in ''|*[!0-9]*) _cnt=0 ;; esac
    [ "$_cnt" -lt 50 ] && _need=1
    for _p in com.google.android.gms com.google.android.gms.unstable com.android.vending; do
      grep -qx "$_p" "$_tl" 2>/dev/null || _need=1
    done
    if [ "$_need" = 1 ] && [ -f "$MODDIR/target_build.sh" ]; then
      log -t FALCON-TRICKY "[service] target list unhealthy (n=$_cnt) - rebuilding"
      sh "$MODDIR/target_build.sh" >/dev/null 2>&1
    fi
    sleep 120
  done
) &
