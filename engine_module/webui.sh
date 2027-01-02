#!/system/bin/sh
# FALCON TRICKY - WebUI backend for the TEE attestation engine.
# Called from webroot/index.html through the root manager's JS bridge.

MODDIR="${0%/*}"
SELF=falcon_tricky
MAIN=falcon_integrity_fix
CONFIG_DIR=/data/adb/store_falcon
MIRROR=/data/adb/modules/falcon_tricky

kv() { echo "$1=$2"; }

mod_version() { sed -n 's/^version=//p' "/data/adb/modules/$1/module.prop" 2>/dev/null | head -1; }
mod_enabled() { if [ -d "/data/adb/modules/$1" ] && [ ! -f "/data/adb/modules/$1/disable" ]; then echo 1; else echo 0; fi; }
engine_alive() { pidof TEESimulator >/dev/null 2>&1 || pidof supervisor >/dev/null 2>&1; }

engine_start() {
  engine_alive && { kv ENGINE running; return 0; }
  ( cd "$MODDIR" && "$MODDIR/supervisor" "$MODDIR/daemon" "$MODDIR" ) >/dev/null 2>&1 &
  sleep 1
  if engine_alive; then kv ENGINE running; else kv ENGINE failed; fi
}
engine_stop() {
  for proc in TEESimulator supervisor daemon; do
    for pid in $(pidof "$proc" 2>/dev/null); do kill -9 "$pid" 2>/dev/null; done
  done
  kv ENGINE stopped
}

status() {
  kv MAIN_VERSION "$(mod_version $MAIN)"
  kv SELF_VERSION "$(mod_version $SELF)"
  kv MAIN_ENABLED "$(mod_enabled $MAIN)"
  kv SELF_ENABLED "$(mod_enabled $SELF)"
  if engine_alive; then kv ENGINE running; else kv ENGINE stopped; fi

  if [ -s "$CONFIG_DIR/keybox.xml" ]; then
    kv KEYBOX_OK 1
    kv KEYBOX_SIZE "$(wc -c < "$CONFIG_DIR/keybox.xml")"
    _h=$(sha256sum "$CONFIG_DIR/keybox.xml" 2>/dev/null | cut -d' ' -f1)
    _bh=$(sed -n 1p "$MODDIR/kb_expiry.txt" 2>/dev/null)
    _bd=$(sed -n 2p "$MODDIR/kb_expiry.txt" 2>/dev/null)
    if [ -n "$_h" ] && [ "$_h" = "$_bh" ]; then kv KEYBOX_EXP "$_bd"; else kv KEYBOX_EXP "?"; fi
  else
    kv KEYBOX_OK 0; kv KEYBOX_SIZE 0; kv KEYBOX_EXP "?"
  fi

  _vbs=$(getprop ro.boot.verifiedbootstate); _lk=$(getprop ro.boot.flash.locked)
  if [ "$_vbs" = "green" ] && [ "$_lk" = "1" ]; then kv BL 1; else kv BL 0; fi

  kv ZYGISK "$(sed -n 's/^version=//p' /data/adb/modules/zygisksu/module.prop 2>/dev/null | head -1)"
  kv TARGETS "$(grep -c . "$CONFIG_DIR/target.txt" 2>/dev/null || echo 0)"
  # (v2.5) extra per-app keybox files in the config root (for [file.xml] sections)
  kv KEYBOXES "$(ls "$CONFIG_DIR"/*.xml 2>/dev/null | sed 's|.*/||' | grep -v '^keybox\.xml$' | tr '\n' ' ' | sed 's/ *$//')"
  _g=0
  for _p in com.google.android.gms com.google.android.gms.unstable com.android.vending; do
    grep -qE "^${_p}!?$" "$CONFIG_DIR/target.txt" 2>/dev/null && _g=$((_g + 1))
  done
  kv GOOGLE "$_g"
  kv FP "$(grep -m1 '^FINGERPRINT=' "$MIRROR/custom.pif.prop" 2>/dev/null | cut -d= -f2-)"
  if ip route 2>/dev/null | grep -q default; then kv ONLINE 1; else kv ONLINE 0; fi
}

toggle() {
  _id="$2"
  case "$_id" in $MAIN|$SELF) ;; *) kv ERROR "unknown module"; return 1 ;; esac
  _d=/data/adb/modules/$_id
  [ -d "$_d" ] || { kv ERROR "not installed"; return 1; }
  if [ -f "$_d/disable" ]; then
    rm -f "$_d/disable"; kv "$_id" 1
  else
    touch "$_d/disable"; kv "$_id" 0
  fi
  if [ "$_id" = "$SELF" ]; then
    if [ -f "$_d/disable" ]; then engine_stop >/dev/null; else engine_start >/dev/null; fi
  fi
  kv REBOOT_REQUIRED 1
}

import_keybox() {
  _src="$2"
  [ -f "$_src" ] || { kv ERROR "file not found"; return 1; }
  grep -q 'AndroidAttestation' "$_src" 2>/dev/null || { kv ERROR "not a keybox"; return 1; }
  grep -q 'PrivateKey' "$_src" 2>/dev/null || { kv ERROR "no private key"; return 1; }
  grep -q 'Certificate' "$_src" 2>/dev/null || { kv ERROR "no certificate"; return 1; }
  mkdir -p "$CONFIG_DIR"
  chmod 755 "$CONFIG_DIR" 2>/dev/null
  [ -s "$CONFIG_DIR/keybox.xml" ] && cp -f "$CONFIG_DIR/keybox.xml" "$CONFIG_DIR/keybox.xml.bak"
  [ -f "$CONFIG_DIR/keybox.xml.bak" ] && chmod 600 "$CONFIG_DIR/keybox.xml.bak" 2>/dev/null
  # (v2.4) the live keybox is readable (644); the backup stays private (600)
  cp -f "$_src" "$CONFIG_DIR/keybox.xml" && chmod 644 "$CONFIG_DIR/keybox.xml" 2>/dev/null && chown 0:0 "$CONFIG_DIR/keybox.xml" 2>/dev/null
  kv KEYBOX imported
}

# (v2.5) normalize target.txt through the main module's target_norm.sh:
# keeps the forced four ("!"), per-app suffixes (! / ?) and [keybox.xml]
# sections consistent after anything appended a line to the file.
norm_target() {
  for _n in /data/adb/modules/falcon_integrity_fix/target_norm.sh \
            /data/adb/modules_update/falcon_integrity_fix/target_norm.sh \
            "$MODDIR/../falcon_integrity_fix/target_norm.sh"; do
    [ -f "$_n" ] && { sh "$_n" "$CONFIG_DIR/target.txt" "$@" >/dev/null 2>&1; return 0; }
  done
  return 1
}

import_target() {
  _src="$2"
  [ -f "$_src" ] || { kv ERROR "file not found"; return 1; }
  grep -q . "$_src" 2>/dev/null || { kv ERROR "empty file"; return 1; }
  mkdir -p "$CONFIG_DIR"
  cp -f "$CONFIG_DIR/target.txt" "$CONFIG_DIR/target.txt.bak" 2>/dev/null
  cp -f "$_src" "$CONFIG_DIR/target.txt"
  chmod 644 "$CONFIG_DIR/target.txt" 2>/dev/null
  norm_target
  kv TARGETS "$(grep -c . "$CONFIG_DIR/target.txt")"
}

target_add() {
  # (v2.4) called as: webui.sh target add <pkg> -> package is $3
  _pkg="$3"
  [ -n "$_pkg" ] || { kv ERROR "no package"; return 1; }
  mkdir -p "$CONFIG_DIR"
  # (v2.4) the Google stack stays in generate mode ("!")
  _line="$_pkg"
  case "$_pkg" in
    com.google.android.gms|com.google.android.gms.unstable|com.android.vending|com.google.android.gsf) _line="${_pkg}!" ;;
  esac
  # (v2.5) add through target_norm.sh: the line lands in the DEFAULT section
  # (a plain append would end up after a [keybox.xml] section). Falls back to
  # an append only when the normalizer script is missing.
  if grep -qE "^${_pkg}[!?]?$" "$CONFIG_DIR/target.txt" 2>/dev/null; then
    norm_target || true
  else
    norm_target "$_line" || echo "$_line" >> "$CONFIG_DIR/target.txt"
  fi
  chmod 644 "$CONFIG_DIR/target.txt" 2>/dev/null
  kv TARGETS "$(grep -c . "$CONFIG_DIR/target.txt")"
}

logs() {
  echo "--- TEESimulator ---"
  logcat -d -t 400 2>/dev/null | grep -iE 'TEESimulator|attest|keystore2' | tail -25
}

case "$1" in
  status) status ;;
  toggle) toggle "$@" ;;
  engine)
    case "$2" in
      start) engine_start ;;
      stop) engine_stop ;;
      restart) engine_stop >/dev/null; engine_start ;;
      *) kv ERROR "engine start|stop|restart" ;;
    esac ;;
  keybox) import_keybox "$@" ;;
  target)
    case "$2" in
      import) import_target "$@" ;;
      add) target_add "$@" ;;
      *) kv TARGETS "$(grep -c . "$CONFIG_DIR/target.txt" 2>/dev/null || echo 0)" ;;
    esac ;;
  logs) logs ;;
  action)
    engine_stop >/dev/null; engine_start
    sh /data/adb/modules/$MAIN/killpi.sh >/dev/null 2>&1
    kv ACTION done ;;
  checker)
    for p in mtaate.checkintegrityma io.github.vvb2060.keyattestation; do
      cmd package resolve-activity --brief "$p" >/dev/null 2>&1 && { monkey -p "$p" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; kv STARTED "$p"; exit 0; }
    done
    kv STARTED none ;;
  reboot) svc power reboot 2>/dev/null || reboot ;;
  *) kv ERROR "usage: webui.sh status|toggle|engine|keybox|target|logs|action|checker|reboot" ;;
esac
