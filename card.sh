#!/system/bin/sh
# FALCON INTEGRITY FIX - live module card (v2.3)
#
# Writes the description= line of module.prop in the classic FALCON card
# format (same text FALCON v3.49 showed in the root manager), so the card
# shows live status instead of the static paragraph in the zip:
#
#   main   : Keybox OK (exp: 2027-01-08) | 🟢 ZygiskNext v1.5.3 | 🟢 BL Spoofed | 👤 Online: 12
#   engine : ⚙️ Engine: Running | Google: 3/3 | 🔑 OK (exp: 2027-01-08)
#
# One writer for every path, so the text cannot drift between them:
#   customize.sh - right after install, before the first reboot (the root
#                  manager reads module.prop as soon as the installer ends)
#   action.sh    - on every Action press
#   service.sh   - every 20 s (main module)
#   engine_module/service.sh - every 20 s (FALCON TRICKY)
#
# usage : sh card.sh main|engine [module_dir] [install]
#           module_dir  defaults to the directory of this script
#           install     engine only: not running yet -> "Waiting for reboot"
# env   : FALCON_CARD_ADB overrides /data/adb (test hook)
# stdout: the card line
# exit  : 0 when module.prop holds the line, 1 otherwise

FALCON_ADB="${FALCON_CARD_ADB:-/data/adb}"
CARD_MODE="${1:-main}"
CARD_DIR="${2:-${0%/*}}"
CARD_CTX="${3:-}"

[ -d "$CARD_DIR" ] || { echo "card: no module dir: $CARD_DIR"; exit 1; }
CARD_PROP="$CARD_DIR/module.prop"

# Keybox expiry date (YYYY-MM-DD). Same fallbacks as the boot service:
# kb_alert field 2 -> kb_expiry_cache field 1 -> kb_expiry.txt line 2.
card_kbexp() {
  _e=$(head -n 1 "$FALCON_ADB/falcon_keysync/kb_alert" 2>/dev/null | cut -d'|' -f2 | tr -d ' \t\r\n')
  case "$_e" in
    ''|unknown|UNKNOWN)
      _e=$(head -n 1 "$FALCON_ADB/falcon_keysync/kb_expiry_cache" 2>/dev/null | cut -d'|' -f1 | tr -d ' \t\r\n')
      ;;
  esac
  case "$_e" in
    ''|unknown|UNKNOWN)
      for _f in "$FALCON_ADB/modules/falcon_tricky/kb_expiry.txt" \
                "$CARD_DIR/kb_expiry.txt" \
                "$FALCON_ADB/modules_update/falcon_tricky/kb_expiry.txt" \
                "$CARD_DIR/engine_module/kb_expiry.txt"; do
        [ -f "$_f" ] || continue
        _e=$(tail -n 1 "$_f" 2>/dev/null | tr -d ' \t\r\n')
        [ -n "$_e" ] && break
      done
      ;;
  esac
  case "$_e" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *) _e="" ;;
  esac
  printf '%s' "$_e"
}

# Replace the description= line atomically (temp file, verify, mv). Prints the
# card line either way; returns 1 when module.prop could not be written.
card_write() {
  _desc="$1"
  printf '%s\n' "$_desc"
  [ -f "$CARD_PROP" ] || return 1
  _want="description=$_desc"
  _cur=$(grep '^description=' "$CARD_PROP" 2>/dev/null | head -n 1)
  [ "$_cur" = "$_want" ] && return 0
  _tmp="$CARD_PROP.tmp.$$"
  _repl=$(printf '%s' "$_desc" | sed 's/[\\&@]/\\&/g' 2>/dev/null)
  sed "s@^description=.*@description=$_repl@" "$CARD_PROP" > "$_tmp" 2>/dev/null
  if [ -s "$_tmp" ] && [ "$(head -c 3 "$_tmp" 2>/dev/null)" = "id=" ] && \
     grep -q '^description=' "$_tmp" 2>/dev/null; then
    chmod 644 "$_tmp" 2>/dev/null
    mv -f "$_tmp" "$CARD_PROP" 2>/dev/null || { rm -f "$_tmp" 2>/dev/null; return 1; }
    return 0
  fi
  rm -f "$_tmp" 2>/dev/null
  return 1
}

card_main() {
  # Zygisk implementation (+ version when the module declares one)
  ZYGISK_IMPL=""
  for _z in "zygisk_next:ZygiskNext" "zygisksu:ZygiskNext" "neozygisk:NeoZygisk" \
            "rezygisk:ReZygisk" "BreZygisk:BreZygisk" "brezygisk:BreZygisk"; do
    _zdir="$FALCON_ADB/modules/${_z%%:*}"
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
  if [ -s "$FALCON_ADB/store_falcon/keybox.xml" ] || [ -f "$FALCON_ADB/store_falcon/target.txt" ] || \
     [ "$(getprop ro.boot.verifiedbootstate 2>/dev/null)" = "green" ] || \
     [ "$(getprop ro.boot.flash.locked 2>/dev/null)" = "1" ]; then
    BL_STATUS="🟢 BL Spoofed"
  else
    BL_STATUS="🔴 BL Unspoofed"
  fi

  # Keybox state + expiry date
  _kba=$(head -n 1 "$FALCON_ADB/falcon_keysync/kb_state" 2>/dev/null | cut -d' ' -f1 | tr -d ' \t\r\n')
  _kbe=$(card_kbexp)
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
      elif [ -s "$FALCON_ADB/store_falcon/keybox.xml" ]; then
        KB_TAG="Keybox OK | "
      fi
      ;;
  esac

  ONLINE_USERS=$(cat "$FALCON_ADB/falcon_online_count" 2>/dev/null || echo 0)
  case "$ONLINE_USERS" in ''|*[!0-9]*) ONLINE_USERS=0 ;; esac

  card_write "${KB_TAG}${ZYGISK_STATUS} | ${BL_STATUS} | 👤 Online: ${ONLINE_USERS}"
}

card_engine() {
  _alive=0
  if [ -f "$CARD_DIR/attest.sh" ]; then
    . "$CARD_DIR/attest.sh" 2>/dev/null
  fi
  if attest_alive >/dev/null 2>&1; then _alive=1; fi
  if [ "$_alive" = 0 ]; then
    pidof TEESimulator >/dev/null 2>&1 && _alive=1
    [ "$_alive" = 0 ] && pidof daemon >/dev/null 2>&1 && _alive=1
  fi
  if [ "$_alive" = 1 ]; then
    ENGINE_TAG="⚙️ Engine: Running"
  elif [ "$CARD_CTX" = "install" ]; then
    ENGINE_TAG="⚙️ Engine: Waiting for reboot"
  else
    ENGINE_TAG="⚙️ Engine: Stopped"
  fi

  TARGET_TXT="$FALCON_ADB/store_falcon/target.txt"
  GOOGLE_PROT=0
  for _pkg in com.google.android.gms com.google.android.gms.unstable com.android.vending; do
    grep -qE "^${_pkg}!?$" "$TARGET_TXT" 2>/dev/null && GOOGLE_PROT=$((GOOGLE_PROT + 1))
  done

  _kbe=$(card_kbexp)
  if [ -n "$_kbe" ]; then __KE=" (exp: $_kbe)"; else __KE=""; fi
  if [ -s "$FALCON_ADB/store_falcon/keybox.xml" ]; then
    _kbst=$(head -n 1 "$FALCON_ADB/falcon_keysync/kb_state" 2>/dev/null | cut -d' ' -f1)
    case "$_kbst" in
      REVOKED*) KB_TAG="🔑 REVOKED${__KE}" ;;
      *)        KB_TAG="🔑 OK${__KE}" ;;
    esac
  else
    KB_TAG="🔑 Missing"
  fi

  card_write "${ENGINE_TAG} | Google: ${GOOGLE_PROT}/3 | ${KB_TAG}"
}

case "$CARD_MODE" in
  engine) card_engine ;;
  *)      card_main ;;
esac
exit $?
