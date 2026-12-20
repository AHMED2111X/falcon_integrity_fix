#!/system/bin/sh
# Attestation-engine adapter — TEESimulator-RS (default, --engine tee).
#
# build.sh copies the selected attest/<engine>.sh into the module as attest.sh.
# customize.sh sources it and calls attest_install (with $ABI_DIR / $ARCH /
# $ZIPFILE / $MODPATH and install_file() + ui_print() in scope). service.sh
# sources it and calls attest_start / attest_alive (with $MODDIR in scope).
# engine.sh (the PIF adapter) keeps spoofProvider off for both engines: the
# attestation layer here is what supplies the hardware-attested keystore.

ATTEST=tee
ATTEST_NAME="TEESimulator-RS"

# Install the native TEE stack out of the flashed module zip.
attest_install() {
    install_file "lib/$ABI_DIR/libTEESimulator.so" "$MODPATH"
    install_file "lib/$ABI_DIR/libinject.so"       "$MODPATH"
    install_file "lib/$ABI_DIR/libsupervisor.so"   "$MODPATH"
    HAS_CERTGEN=0
    if unzip -l "$ZIPFILE" 2>/dev/null | grep -q "lib/$ABI_DIR/libcertgen.so"; then
        install_file "lib/$ABI_DIR/libcertgen.so" "$MODPATH"
        HAS_CERTGEN=1
    fi
    mv "$MODPATH/libinject.so"     "$MODPATH/inject"
    mv "$MODPATH/libsupervisor.so" "$MODPATH/supervisor"
    install_file "tee_classes.dex" "$MODPATH"
    chmod 755 "$MODPATH/inject" "$MODPATH/supervisor" 2>/dev/null
    if [ "$HAS_CERTGEN" -eq 1 ]; then
        ui_print "TEESim installed ($ABI_DIR, native certgen)"
    else
        ui_print "TEESim installed ($ABI_DIR)"
    fi
}

# TEESimulator is started after sys.boot_completed (it needs a fully-booted
# system), so it does NOT want the early start.
attest_early() { return 1; }

# Fork-based supervisor + daemon (TEESimulator-RS standard pattern).
# The native set must match the bitness of the keystore daemon (the injection
# target), not just the CPU: a 64-bit kernel with a 32-bit userspace is common
# on older Samsung/Nubia ROMs. The target is keystore2 on Android 12+ and the
# legacy `keystore` on Android 10/11. Pick the matching set from lib/<abi>/.
attest_match_abi() {
    _ks=$(pidof keystore2 2>/dev/null | awk '{print $1}')
    [ -n "$_ks" ] || _ks=$(pidof keystore 2>/dev/null | awk '{print $1}')
    [ -n "$_ks" ] || return 0
    _kcls=$(od -An -tu1 -j4 -N1 "/proc/$_ks/exe" 2>/dev/null | tr -d ' \t\r\n')
    _cpu=$(getprop ro.product.cpu.abi 2>/dev/null)
    case "$_cpu" in
        x86_64|x86) _a64=x86_64; _a32=x86 ;;
        *)          _a64=arm64-v8a; _a32=armeabi-v7a ;;
    esac
    case "$_kcls" in
        1) _use=$_a32 ;;
        2) _use=$_a64 ;;
        *) return 0 ;;
    esac
    _src="$MODDIR/lib/$_use"
    [ -d "$_src" ] || return 0
    [ -f "$_src/libinject.so" ] && cp -f "$_src/libinject.so" "$MODDIR/inject" 2>/dev/null
    [ -f "$_src/libsupervisor.so" ] && cp -f "$_src/libsupervisor.so" "$MODDIR/supervisor" 2>/dev/null
    [ -f "$_src/libTEESimulator.so" ] && cp -f "$_src/libTEESimulator.so" "$MODDIR/libTEESimulator.so" 2>/dev/null
    [ -f "$_src/libcertgen.so" ] && cp -f "$_src/libcertgen.so" "$MODDIR/libcertgen.so" 2>/dev/null
    chmod 755 "$MODDIR/inject" "$MODDIR/supervisor" 2>/dev/null
    return 0
}

# Output goes to the FALCON daemon log so crashes are visible in the WebUI.
attest_start() {
    attest_match_abi
    mkdir -p /data/adb/falcon 2>/dev/null
    _log=/data/adb/falcon_daemon.log
    _lines=$(wc -l < "$_log" 2>/dev/null)
    case "$_lines" in ''|*[!0-9]*) _lines=0 ;; esac
    if [ "$_lines" -gt 400 ]; then
        tail -n 200 "$_log" > "$_log.tmp" 2>/dev/null && mv -f "$_log.tmp" "$_log" 2>/dev/null
    fi
    printf '\n[%s] attest_start abi=%s zygote=%s libcls=%s\n' "$(date 2>/dev/null)" \
        "$(getprop ro.product.cpu.abilist 2>/dev/null)" "$(getprop ro.zygote 2>/dev/null)" \
        "$(od -An -tu1 -j4 -N1 "$MODDIR/libTEESimulator.so" 2>/dev/null | tr -d ' \t\r\n')" >> "$_log" 2>/dev/null
    # Run from the module directory: TEESimulator's injection command is the
    # relative "exec ./inject ..." and inherits the daemon's working directory.
    (
        cd "$MODDIR" 2>/dev/null || exit 1
        exec "$MODDIR/supervisor" "$MODDIR/daemon" "$MODDIR"
    ) >> "$_log" 2>&1 &
}

# True while the TEE daemon is alive.
attest_alive() {
    pidof TEESimulator >/dev/null 2>&1 || pidof daemon >/dev/null 2>&1
}

# keybox.xml / target.txt changed. TEESimulator-RS watches /data/adb/store_falcon
# itself, so there is nothing to poke.
attest_notify() { return 0; }
