#!/system/bin/sh
# FALCON TRICKY - prepare the engine configuration directory early.
MODPATH="${0%/*}"
CONFIG_DIR=/data/adb/store_falcon

mkdir -p "$CONFIG_DIR"
chmod 700 "$CONFIG_DIR" 2>/dev/null

# First boot / fresh data: seed the bundled keybox and target list.
if [ ! -s "$CONFIG_DIR/keybox.xml" ] && [ -s "$MODPATH/keybox.xml" ]; then
  cp -f "$MODPATH/keybox.xml" "$CONFIG_DIR/keybox.xml"
  chmod 600 "$CONFIG_DIR/keybox.xml" 2>/dev/null
fi
if [ ! -s "$CONFIG_DIR/target.txt" ] && [ -s "$MODPATH/target.txt" ]; then
  cp -f "$MODPATH/target.txt" "$CONFIG_DIR/target.txt"
fi

# Keybox backup (v1.4): revive() restores the live copy from this file when
# the active keybox is lost or truncated, so keep one at all times.
if [ -s "$CONFIG_DIR/keybox.xml" ] && [ ! -s "$CONFIG_DIR/keybox.xml.bak" ]; then
  cp -f "$CONFIG_DIR/keybox.xml" "$CONFIG_DIR/keybox.xml.bak" 2>/dev/null
elif [ ! -s "$CONFIG_DIR/keybox.xml" ] && [ -s "$CONFIG_DIR/keybox.xml.bak" ]; then
  cp -f "$CONFIG_DIR/keybox.xml.bak" "$CONFIG_DIR/keybox.xml" 2>/dev/null
fi
[ -f "$CONFIG_DIR/keybox.xml" ] && chmod 600 "$CONFIG_DIR/keybox.xml" 2>/dev/null
[ -f "$CONFIG_DIR/keybox.xml.bak" ] && chmod 600 "$CONFIG_DIR/keybox.xml.bak" 2>/dev/null

# Status files from the previous boot are stale.
rm -f "$CONFIG_DIR/tee_status.txt" "$CONFIG_DIR/tee_status" 2>/dev/null
