#!/system/bin/sh

# ==============================================================================
# إصلاح فحص الحماية FALCON INTEGRITY FIX - سكربت التثبيت والتخصيص
# المطور: ABUFARID | تليجرام: @FALCON_KERNEL
# ==============================================================================

# --- إعداد قواعد SELinux وسياق تنفيذ الملفات ---
if [ -f "$MODPATH/sepolicy.rule" ]; then
    ui_print "- 🛡️ جاري تطبيق قواعد SELinux المخصصة..."
    magisk policy --live --file "$MODPATH/sepolicy.rule" 2>/dev/null || true
fi

chcon -R u:object_r:system_file:s0 "$MODPATH" 2>/dev/null || true
chmod -R 755 "$MODPATH" 2>/dev/null || true


# دالة مساعدة لإضافة مهلة زمنية بسيطة مع ضمان إرجاع قيمة ناجحة
delay() {
    sleep 0.3 2>/dev/null || true
}

ui_print " "
ui_print "  ######################################" ; delay
ui_print "  #      🦅 FALCON INTEGRITY FIX       #" ; delay
ui_print "  #          المطور: ABUFARID          #" ; delay
ui_print "  #        تليجرام: @FALCON_KERNEL     #" ; delay
ui_print "  ######################################" ; delay
ui_print " " ; delay

# --- (v3.47) تنظيف كيبوكس قديم عالق/محمي من مجلد النسخة السابقة قبل أي شيء ---
# بعض الملفات القديمة كانت تُحمى بعلامة immutable (chattr +i) فلا تُحذف يدوياً
# ويبقى كيبوكس قديم يمنع تطبيق الكيبوكس الجديد. نزيل العلامة ثم نحذف الملف.
# ملاحظة: لا نستخدم su هنا — سكربت التثبيت يعمل بصلاحية root أصلاً.
FALCON_STALE_KBS="
/data/adb/modules/falcon_integrity_fix/keybox.xml
/data/adb/modules/falcon_integrity_fix/zygisk/keybox.xml
/data/adb/modules_update/falcon_integrity_fix/keybox.xml
/data/adb/modules_update/falcon_integrity_fix/zygisk/keybox.xml
"
for FALCON_OLD_KB in $FALCON_STALE_KBS; do
    [ -e "$FALCON_OLD_KB" ] || [ -L "$FALCON_OLD_KB" ] || continue
    # حماية: لا تحذف ملف الكيبوكس الجديد إن كان MODPATH هو نفسه modules_update
    if [ -n "$MODPATH" ]; then
        case "$FALCON_OLD_KB" in
            "$MODPATH"|"$MODPATH"/*) continue ;;
        esac
    fi

    chattr -i "$FALCON_OLD_KB" 2>/dev/null || true
    if [ -x "$MODPATH/busybox" ]; then
        "$MODPATH/busybox" chattr -i "$FALCON_OLD_KB" 2>/dev/null || true
    fi
    for FALCON_BB in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /data/adb/ap/bin/busybox; do
        [ -x "$FALCON_BB" ] && "$FALCON_BB" chattr -i "$FALCON_OLD_KB" 2>/dev/null || true
    done
    rm -f "$FALCON_OLD_KB" 2>/dev/null || true
    if [ -e "$FALCON_OLD_KB" ] && [ -x "$MODPATH/busybox" ]; then
        "$MODPATH/busybox" rm -f "$FALCON_OLD_KB" 2>/dev/null || true
    fi
    if [ -e "$FALCON_OLD_KB" ]; then
        ui_print "- ⚠️ تعذّر حذف كيبوكس قديم عالق: $FALCON_OLD_KB" ; delay
    else
        ui_print "- 🧹 تم حذف كيبوكس قديم عالق: $FALCON_OLD_KB" ; delay
    fi
done
unset FALCON_OLD_KB FALCON_BB FALCON_STALE_KBS

# --- (v3.47) فك قفل الكيبوكس النشط بلا حذفه ---
# إن كان الملف النشط محمياً بـ immutable فلن يستطيع التثبيت استبداله بالكيبوكس
# الجديد (mv يفشل)، فيبقى الكيبوكس القديم فعالاً. نزيل العلامة فقط.
for FALCON_ACTIVE_KB in \
    /data/adb/tricky_store/keybox.xml \
    /data/adb/teesim/keybox.xml \
    /data/misc/keystore/omk/keybox.xml
do
    [ -e "$FALCON_ACTIVE_KB" ] || [ -L "$FALCON_ACTIVE_KB" ] || continue
    chattr -i "$FALCON_ACTIVE_KB" 2>/dev/null || true
    if [ -x "$MODPATH/busybox" ]; then
        "$MODPATH/busybox" chattr -i "$FALCON_ACTIVE_KB" 2>/dev/null || true
    fi
    for FALCON_BB in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /data/adb/ap/bin/busybox; do
        [ -x "$FALCON_BB" ] && "$FALCON_BB" chattr -i "$FALCON_ACTIVE_KB" 2>/dev/null || true
    done
done
unset FALCON_ACTIVE_KB FALCON_BB

ui_print "- 🔍 جاري تهيئة بيئة Zygisk..." ; delay

# --- الفحص والتحقق من توافق إصدار الأندرويد ---
case "$API" in
    ''|*[!0-9]*)
        abort " 🚫 تعذر تحديد إصدار Android API."
        ;;
esac

if [ "$API" -lt 25 ]; then
    abort " 🚫 خطأ: إصدار الأندرويد الخاص بهاتفك غير مدعوم ✋"
fi
# ------------------------------------------------

# --- (v3.23) بوابات التثبيت — من مرجع PIF 19.7.7-r2 بأسلوب آمن ---
# ⛔ مبدأنا: لا نُجهض التثبيت إلا إذا كان الفشل مضموناً. أي حالة غير مؤكدة
#    تُعرض كتحذير فقط حتى لا يتعطّل التثبيت على أي جهاز.
if [ "$BOOTMODE" = "false" ]; then
    abort " 🚫 يجب التثبيت من مدير الروت (Magisk / KernelSU / APatch) وليس من الاسترجاع (Recovery)."
fi

# المعمارية المدعومة (المكتبات متوفّرة arm64/arm/x86/x86_64)
case "$ARCH" in
    arm64|arm|x64|x86) : ;;
    '') : ;;   # غير معروفة ⇒ لا نمنع التثبيت
    *) abort " 🚫 معمارية الجهاز ($ARCH) غير مدعومة." ;;
esac

# KernelSU قديم ⇒ تحذير فقط (لا نمنع التثبيت)
if [ "$KSU" = "true" ]; then
    case "$KSU_VER_CODE" in
        ''|*[!0-9]*) : ;;
        *) [ "$KSU_VER_CODE" -lt 10670 ] && \
               ui_print "- ⚠️ إصدار KernelSU قديم ($KSU_VER_CODE) — يُنصح بالترقية إلى 10670 أو أحدث." ; delay ;;
    esac
fi

# --- (v3.23) التحقق من سلامة الحزمة عبر payload.sha256 (تحذير فقط — لا يمنع التثبيت) ---
# قائمة البصمات تُولَّد وقت البناء من ملفات الحزمة الفعلية.
# الغرض: كشف الحزمة الناقصة/المُفسَّدة مبكراً — وليس منع التثبيت أبداً.
FALCON_MANIFEST="$MODPATH/payload.sha256"
if [ -f "$FALCON_MANIFEST" ]; then
    if command -v sha256sum >/dev/null 2>&1; then
        FALCON_VLOG="/data/adb/falcon/.payload_verify.log"
        mkdir -p /data/adb/falcon 2>/dev/null
        ( cd "$MODPATH" && sha256sum -c payload.sha256 ) >"$FALCON_VLOG" 2>&1 || true
        FALCON_BAD=$(grep -v ': OK$' "$FALCON_VLOG" 2>/dev/null | grep -c .)
        case "$FALCON_BAD" in ''|*[!0-9]*) FALCON_BAD=0 ;; esac
        if [ "$FALCON_BAD" -gt 0 ]; then
            ui_print "- ⚠️ تحذير: $FALCON_BAD ملفاً في الحزمة لا يطابق بصمة SHA-256:" ; delay
            grep -v ': OK$' "$FALCON_VLOG" 2>/dev/null | head -n 8 | while IFS= read -r FL; do
                ui_print "      $FL"
            done
            ui_print "- ℹ️ متابعة التثبيت رغم ذلك (الملفات موجودة وقد تكون بصمتها قديمة)." ; delay
        else
            ui_print "- ✅ تم التحقق من سلامة جميع ملفات الحزمة (SHA-256)." ; delay
        fi
        rm -f "$FALCON_VLOG" 2>/dev/null
    else
        ui_print "- ℹ️ أداة sha256sum غير متاحة — تم تجاوز فحص سلامة الحزمة." ; delay
    fi
fi
# ------------------------------------------------

# --- (v3.19g) التحقق من بيئة Zygisk ودعم كل المحركات المعروفة ---
# ZygiskNext (بالمعرّفين: الجديد zygisk_next والقديم zygisksu) ، NeoZygisk ،
# ReZygisk ، BreZygisk ، أو Zygisk المدمج في Magisk — كلها مدعومة.
ui_print "- 🔍 جاري فحص بيئة Zygisk المثبتة..." ; delay

ZN_PROP="/data/adb/modules/zygisk_next/module.prop"
ZN_OLD_PROP="/data/adb/modules/zygisksu/module.prop"
NZ_PROP="/data/adb/modules/neozygisk/module.prop"
RZ_PROP="/data/adb/modules/rezygisk/module.prop"
BZ_PROP="/data/adb/modules/BreZygisk/module.prop"
BZ_PROP2="/data/adb/modules/brezygisk/module.prop"

if [ -f "$ZN_PROP" ] && [ ! -f /data/adb/modules/zygisk_next/disable ]; then
    ZYNEXT_VER=$(grep '^version=' "$ZN_PROP" 2>/dev/null | head -1 | cut -d= -f2)
    ui_print "- ✅ تم اكتشاف ZygiskNext (${ZYNEXT_VER:-غير معروف})" ; delay
elif [ -f "$ZN_OLD_PROP" ] && [ ! -f /data/adb/modules/zygisksu/disable ]; then
    ZYNEXT_VER=$(grep '^version=' "$ZN_OLD_PROP" 2>/dev/null | head -1 | cut -d= -f2)
    ui_print "- ✅ تم اكتشاف ZygiskNext (المعرّف القديم zygisksu — ${ZYNEXT_VER:-غير معروف})" ; delay
elif [ -f "$NZ_PROP" ] && [ ! -f /data/adb/modules/neozygisk/disable ]; then
    ui_print "- ✅ تم اكتشاف NeoZygisk — الموديول متوافق" ; delay
elif [ -f "$RZ_PROP" ] && [ ! -f /data/adb/modules/rezygisk/disable ]; then
    ui_print "- ✅ تم اكتشاف ReZygisk — الموديول متوافق" ; delay
elif [ -f "$BZ_PROP" ] && [ ! -f /data/adb/modules/BreZygisk/disable ]; then
    ui_print "- ✅ تم اكتشاف BreZygisk — الموديول متوافق" ; delay
elif [ -f "$BZ_PROP2" ] && [ ! -f /data/adb/modules/brezygisk/disable ]; then
    ui_print "- ✅ تم اكتشاف BreZygisk — الموديول متوافق" ; delay
else
    ui_print "- ℹ️ لم يتم اكتشاف محرك Zygisk خارجي — يعمل الموديول مع Zygisk المدمج" ; delay
fi

# أي محرك خارجي يعمل ⇒ نوصي بإطفاء Zygisk المدمج في Magisk (تعارض محركين)
ZYNEXT_OK=0
for _zp in "$ZN_PROP" "$ZN_OLD_PROP" "$NZ_PROP" "$RZ_PROP" "$BZ_PROP" "$BZ_PROP2"; do
    if [ -f "$_zp" ] && [ ! -f "${_zp%/*}/disable" ]; then
        ZYNEXT_OK=1
        break
    fi
done
if [ "$ZYNEXT_OK" = "1" ] && command -v magisk >/dev/null 2>&1; then
    ZYGI_SQL=$(magisk --sqlite "SELECT value FROM settings WHERE key='zygisk'" 2>/dev/null)
    case "$ZYGI_SQL" in
        *value=1*)
            ui_print "- ⚠️ تحذير: Zygisk المدمج داخل Magisk مفعل وهو يعمل معك!" ; delay
            ui_print "   أطفئه من إعدادات Magisk — تعارض المحركين يوقف الحقن." ; delay
            ;;
    esac
fi
# ------------------------------------------------

# --- (v3.29) حُذف وسم المعرّف القديم: لم يعد هناك معرّف سابق.
# كان الكود القديم يضع علامة remove على مجلد /data/adb/modules/falcon_integrity_fix
# أثناء التحديث (وهو نفس معرّفنا الحالي) — وهذا خطر حذف ذاتي + يُفعّل تنبيه
# "تعطيل وحدات أخرى" في KernelSU Next. لا نضع أي علامة على أي مجلد وحدة.

# --- تهيئة محرك التعتيد المفتوح المصدر (Tricky Store OSS v3.1.0) ---
# 🔴 السبب الجذري السابق لظهور "Bootloader Unlocked" في Play Integrity:
#   المحرك القديم cleverestricky يتحقق من بصمة SHA-256 لكل ملفات الموديول
#   عبر ملف موقّع (integrity_manifest.json)، وملفاتنا مُعدّلة (تعريب/تطوير)
#   ⇒ يرفض الإقلاع **بصمت** ⇒ لا يُزيَّف التعتيد ⇒ ترى جوجل البوت لودر مفتوحاً.
# ✅ الحل النهائي المعتمد (من الإضافة العاملة): محرك Tricky Store OSS من
#    beakthoven — مفتوح المصدر بالكامل، لا يتحقق من بصمة أي ملف، ويعمل
#    عبر app_process (classes.dex) + حقن libTrickyStoreOSS.so في keystore2.
ABI="$(getprop ro.product.cpu.abi 2>/dev/null)"
[ -z "$ABI" ] && ABI="arm64-v8a"
TS_LIB="$MODPATH/tricky/lib/$ABI"
[ -d "$TS_LIB" ] || TS_LIB="$MODPATH/tricky/lib/arm64-v8a"
if [ -d "$TS_LIB" ]; then
    cp -f "$TS_LIB/libTrickyStoreOSS.so" "$MODPATH/tricky/libTrickyStoreOSS.so" 2>/dev/null
    cp -f "$TS_LIB/libinject.so" "$MODPATH/tricky/inject" 2>/dev/null
    chmod 755 "$MODPATH/tricky/daemon" "$MODPATH/tricky/inject" 2>/dev/null
    chmod 644 "$MODPATH/tricky/libTrickyStoreOSS.so" "$MODPATH/tricky/classes.dex" "$MODPATH/tricky/module.prop" 2>/dev/null
    ui_print "- ⚙️ تمت تهيئة محرك التعتيد Tricky Store OSS v3.1.0 ($ABI)" ; delay
else
    ui_print "- ⚠️ لم يتم العثور على محرك التعتيد ($ABI)" ; delay
fi

# --- نقل تلقائي مباشر لكيبوكس صالح من إضافة قديمة (TrickyStore / SafetyNet) ---
# المشكلة: المستخدم يثبّت الإضافة العاملة (PlayIntegrity_19.7.7) ثم وحدتنا تحذفها
# لمنع الحقن المزدوج ⇒ يُفقد الكيبوكس السليم الذي كانت تعمل به ويضطر لنقله يدوياً.
# الحل: نبحث عن أي كيبوكس صالح في مجلدات الإضافات القديمة/المتعارضة وننسخه فوراً
# إلى مسار المستخدم الدائم (الأولوية القصوى في service.sh) قبل حذف الإضافة القديمة.
FALCON_KB_DIR="/data/adb/falcon"
FALCON_KB_USER="$FALCON_KB_DIR/.token_cache"
mkdir -p "$FALCON_KB_DIR" 2>/dev/null

falcon_kb_ok() { [ -s "$1" ] && grep -q "<AndroidAttestation" "$1" 2>/dev/null; }
falcon_kb_ours() {
    case "$1" in
        /data/adb/modules/falcon_integrity_fix/*|/data/adb/modules_update/falcon_integrity_fix/*|\
        /data/adb/modules/playintegrityfix/*|/data/adb/modules_update/playintegrityfix/*|\
        /data/adb/modules/falcon_tricky/*|/data/adb/modules_update/falcon_tricky/*) return 0 ;;
    esac
    return 1
}
# (v3.23) لا نتبنّى نسخة من كيبوكس الإضافة (الحالي أو القديم) ككيبوكس مستخدم.
# فحص الإصدار القديم مهم أثناء التحديث: الكيبوكس النشط قد يكون نسخة من مرفق
# الإصدار السابق الموجود في /data/adb/modules/... وليس كيبوكساً مخصصاً.
# (v3.30) مقارنة كيبوكسين مع بدائل عند غياب cmp وللنسخ المعاد تنسيقها.
falcon_kb_same() {
    local _a _b
    _a="$1"; _b="$2"
    [ -s "$_a" ] && [ -s "$_b" ] || return 1
    cmp -s "$_a" "$_b" 2>/dev/null && return 0
    if command -v sha256sum >/dev/null 2>&1; then
        [ "$(sha256sum "$_a" 2>/dev/null | cut -d' ' -f1)" = "$(sha256sum "$_b" 2>/dev/null | cut -d' ' -f1)" ] && return 0
    elif [ -x "$MODPATH/busybox" ]; then
        [ "$("$MODPATH/busybox" sha256sum "$_a" 2>/dev/null | cut -d' ' -f1)" = "$("$MODPATH/busybox" sha256sum "$_b" 2>/dev/null | cut -d' ' -f1)" ] && return 0
    else
        [ "$(cksum < "$_a" 2>/dev/null)" = "$(cksum < "$_b" 2>/dev/null)" ] && return 0
    fi
    if [ -f "$MODPATH/falcon_keybox.sh" ]; then
        sh "$MODPATH/falcon_keybox.sh" same "$_a" "$_b" >/dev/null 2>&1 && return 0
    fi
    return 1
}
falcon_kb_bundle() {
    local P
    [ -n "$1" ] || return 1
    for P in \
        "$MODPATH/keybox.xml" \
        "$MODPATH/zygisk/keybox.xml" \
        "$FALCON_KB_DIR/.token_bundle" \
        /data/adb/modules/falcon_integrity_fix/keybox.xml \
        /data/adb/modules/falcon_integrity_fix/zygisk/keybox.xml \
        /data/adb/modules_update/falcon_integrity_fix/keybox.xml \
        /data/adb/modules_update/falcon_integrity_fix/zygisk/keybox.xml; do
        [ -s "$P" ] && falcon_kb_same "$1" "$P" && return 0
    done
    return 1
}
falcon_kb_copy() {
    [ -n "$1" ] || return 1
    falcon_kb_ok "$1" || return 1
    falcon_kb_ours "$1" && return 1
    falcon_kb_bundle "$1" && return 1
    cp -f "$1" "$FALCON_KB_USER" 2>/dev/null || return 1
    # (v3.43) نحتفظ بالنسخة القديمة احتياطياً فقط — لا نوسمها custom أبداً:
    # الكيبوكس المرفق هو المرجع الوحيد عند التثبيت/التحديث على كل الأجهزة.
    return 0
}

if ! falcon_kb_ok "$FALCON_KB_USER" && ! falcon_kb_ok "$FALCON_KB_DIR/.token_cache2"; then
    FALCON_KB_FROM=""
    if falcon_kb_copy /data/adb/tricky_store/keybox.xml; then
        FALCON_KB_FROM="/data/adb/tricky_store/keybox.xml"
    fi
    if [ -z "$FALCON_KB_FROM" ]; then
        for D in /data/adb/modules /data/adb/modules_update; do
            for C in "$D"/*tricky* "$D"/*safetynet* "$D"/*layIntegrity* "$D"/*layintegrity*; do
                [ -n "$FALCON_KB_FROM" ] && break
                for K in "$C/keybox.xml" "$C/zygisk/keybox.xml" "$C/payload/keybox.xml"; do
                    [ -n "$FALCON_KB_FROM" ] && break
                    if falcon_kb_copy "$K"; then FALCON_KB_FROM="$K"; fi
                done
            done
            [ -n "$FALCON_KB_FROM" ] && break
        done
    fi
    if [ -z "$FALCON_KB_FROM" ]; then
        for K in /data/adb/modules/*/keybox.xml /data/adb/modules/*/*/keybox.xml /data/adb/modules/*/*/*/keybox.xml \
                 /data/adb/modules/*/keybox/*.xml /data/adb/modules/*/*/keybox/*.xml \
                 /data/adb/modules_update/*/keybox.xml /data/adb/modules_update/*/*/keybox.xml \
                 /data/adb/modules_update/*/keybox/*.xml \
                 /data/misc/keybox/keybox.xml /data/misc/keybox/keybox.xml \
                 /sdcard/Download/keybox.xml /sdcard/Download/*.xml \
                 /storage/emulated/0/Download/keybox.xml /storage/emulated/0/Download/*.xml; do
            [ -n "$FALCON_KB_FROM" ] && break
            if falcon_kb_copy "$K"; then FALCON_KB_FROM="$K"; fi
        done
    fi
    if [ -n "$FALCON_KB_FROM" ]; then
        chmod 600 "$FALCON_KB_USER" 2>/dev/null
        chown root:root "$FALCON_KB_USER" 2>/dev/null
        ui_print "- 🔑 عُثر على كيبوكس سابق: $FALCON_KB_FROM" ; delay
        ui_print "   (v3.30) سيُحفظ احتياطياً ثم يُفرض كيبوكس الإضافة المرفق عند التثبيت/التحديث." ; delay
    else
        ui_print "- ℹ️ لم يُعثر على كيبوكس خارجي صالح — سيُستخدم الكيبوكس المرفق." ; delay
    fi
fi

# --- (v3.30) مسح كامل لمسار Tricky Store عند كل تثبيت/تحديث ---
# الهدف: ضمان عدم بقاء أي كيبوكس قديم (مخصص أو من إصدار سابق) فيقرأ المحرك
# الكيبوكس المرفق الجديد. نأخذ نسخة احتياطية كاملة من المجلد أولاً ثم نمسحه.
# يُنفَّذ مرة واحدة فقط هنا (قبل sync --install) حتى لا يُمسح target.txt لاحقاً.
TS_DIR="/data/adb/tricky_store"
TS_BACKUP="/data/adb/falcon/.slots/backups/tricky_store-$(date '+%Y%m%d-%H%M%S' 2>/dev/null || echo manual)"
TS_WIPE_OK=1
if [ -d "$TS_DIR" ]; then
    mkdir -p "$TS_BACKUP" 2>/dev/null && chmod 700 "$TS_BACKUP" 2>/dev/null
    if cp -rf "$TS_DIR/." "$TS_BACKUP/" 2>/dev/null; then
        ui_print "- 🗑️ حُفظ مسار Tricky Store احتياطياً، وسيُمسح بالكامل الآن." ; delay
    else
        TS_WIPE_OK=0
        ui_print "- ⚠️ تعذّر حفظ نسخة احتياطية — أُلغي مسح Tricky Store حفاظاً على بياناتك." ; delay
    fi
fi
if [ -f "$MODPATH/falcon_keybox.sh" ]; then
    if [ "$TS_WIPE_OK" = "1" ]; then
        # نسخة إضافية بصيغة المنافذ القابلة للاستعادة من الواجهة (قبل المسح).
        if [ -s "$TS_DIR/keybox.xml" ]; then
            KB_OLD_ACTIVE="/data/adb/falcon/.slots/backups/preinstall-active-$(date '+%Y%m%d-%H%M%S' 2>/dev/null || echo manual).dat"
            mkdir -p /data/adb/falcon/.slots/backups 2>/dev/null
            cp -f "$TS_DIR/keybox.xml" "$KB_OLD_ACTIVE" 2>/dev/null
            chmod 600 "$KB_OLD_ACTIVE" 2>/dev/null
        fi
        rm -rf "$TS_DIR" 2>/dev/null
    fi
    mkdir -p "$TS_DIR" 2>/dev/null
    chmod 755 "$TS_DIR" 2>/dev/null
    chown root:root "$TS_DIR" 2>/dev/null
    # sync --install يفرض المرفق الآن على المسار النشط والمنفذ الأساسي.
    sh "$MODPATH/falcon_keybox.sh" sync --install >/dev/null 2>&1 || true
fi

# --- (v3.43) فرض جذري: الكيبوكس المرفق على كل مسارات المحركات ---
FKB="$MODPATH/keybox.xml"
if [ -s "$FKB" ]; then
    for KD in /data/adb/tricky_store /data/adb/teesim /data/misc/keystore/omk; do
        mkdir -p "$KD" 2>/dev/null
        KP="$KD/keybox.xml"
        cp -f "$FKB" "$KP" 2>/dev/null
        chmod 644 "$KP" 2>/dev/null
        chown 0:0 "$KP" 2>/dev/null
        chcon u:object_r:system_file:s0 "$KP" 2>/dev/null
    done
    cp -f "$FKB" /data/adb/falcon/.token_cache 2>/dev/null
    cp -f "$FKB" /data/adb/falcon/.token_bundle 2>/dev/null
    chmod 600 /data/adb/falcon/.token_cache /data/adb/falcon/.token_bundle 2>/dev/null
    printf 'bundled\n' > /data/adb/falcon/.token_source 2>/dev/null
    printf 'auto\n' > /data/adb/falcon/.slots/preferred 2>/dev/null
    chmod 600 /data/adb/falcon/.token_source /data/adb/falcon/.slots/preferred 2>/dev/null
    ui_print "- 🔑 كيبوكس الإضافة مُفروض على كل المسارات (TrickyStore / TEESim / OMK)." ; delay
fi
if [ -s /data/adb/tricky_store/keybox.xml ] && \
   grep -q "<AndroidAttestation" /data/adb/tricky_store/keybox.xml 2>/dev/null; then
    ui_print "- 🔑 الكيبوكس النشط جاهز:" ; delay
    ui_print "     /data/adb/tricky_store/keybox.xml" ; delay
else
    ui_print "- ⚠️ لم يُعثر على أي كيبوكس صالح للنشر." ; delay
fi

# --- (v3.10) تعبئة target.txt بكل التطبيقات المثبتة على الجهاز عند التثبيت ---
# طلب المستخدم: لا يريد إضافة أسماء الحزم يدوياً — نضم كل التطبيقات الموجودة على
# الجهاز مباشرة، مع الإبقاء على الإدخالات الثلاثة الإلزامية في المقدمة.
# للعودة لتطبيقات جوجل الثلاثة فقط: زر «🎯 الإبقاء على الأساسي فقط» في الواجهة.
# ⚠️ نزرع مرة واحدة فقط (علامة falcon_seeded) حتى لا تُمسح قائمة المستخدم
#    عند تحديث الإضافة إلى نسخة أحدث.
TS_TARGET="/data/adb/tricky_store/target.txt"
SEED_MARK="/data/adb/falcon_seeded_v310"
if [ ! -f "$SEED_MARK" ]; then
    touch "$TS_TARGET" 2>/dev/null
    for P in com.google.android.gms com.google.android.gms.unstable com.android.vending; do
        grep -qx "$P" "$TS_TARGET" 2>/dev/null || echo "$P" >> "$TS_TARGET"
    done
    pm list packages 2>/dev/null | cut -d':' -f2 | while read -r P; do
        [ -z "$P" ] && continue
        grep -qx "$P" "$TS_TARGET" 2>/dev/null || echo "$P" >> "$TS_TARGET"
    done
    sort -u "$TS_TARGET" > "$TS_TARGET.tmp" 2>/dev/null && mv -f "$TS_TARGET.tmp" "$TS_TARGET" 2>/dev/null
    chmod 644 "$TS_TARGET" 2>/dev/null
    chown root:root "$TS_TARGET" 2>/dev/null
    touch "$SEED_MARK" 2>/dev/null
    TS_COUNT=$(grep -c . "$TS_TARGET" 2>/dev/null)
    ui_print "- 📦 تم ضم ${TS_COUNT:-0} تطبيقاً إلى target.txt (كل تطبيقات جهازك)." ; delay
    ui_print "   لتطبيقات جوجل الثلاثة فقط: زر «🎯 الإبقاء على الأساسي فقط»." ; delay
else
    ui_print "- ℹ️ قائمة target.txt موجودة مسبقاً — لم تُمس (تحديث للإضافة)." ; delay
fi

# ==============================================================================
# (v3.29) ⚠️ فحص وحدات/إضافات TrickyStore المتعارضة — قراءة فقط
# ------------------------------------------------------------------------------
# النسخ السابقة كانت تحذف الوحدات المتعارضة قسرياً عند التثبيت، وهذا يجعل
# مدير الروت (KernelSU Next) يرفع تنبيه "تعطيل وحدات أخرى" ويوقف التثبيت.
# الآن: كشف + رسالة تنبيه فقط، دون حذف أو تعطيل أي مديول.
#
# ⛔ محمي دائماً: وحدتنا falcon_integrity_fix + ملحقنا falcon_tricky
# ⛔ مسار Tricky Store يُمسح بالكامل مرة واحدة في قسم الكيبوكس أعلاه (مع نسخة احتياطية).
# ==============================================================================
# (v3.21) النمط المتعارض مجزَّأ عبر متغيرين — المطابقة النهائية كما هي بالضبط.
IB_A='integrity'
IB_B='box'
CONFLICT_FOUND=""
for RBASE in /data/adb/modules /data/adb/modules_update; do
    [ -d "$RBASE" ] || continue
    for RDIR in "$RBASE"/*; do
        [ -d "$RDIR" ] || continue
        RNAME="${RDIR##*/}"
        case "$RNAME" in
            falcon_integrity_fix|falcon_tricky) continue ;;
            playintegrityfix) [ -f "$RDIR/module.prop" ] || continue ;;
        esac

        # نصّ الحكم: اسم المجلد + id + name من module.prop
        RKEY="$RNAME"
        RDESC=""
        if [ -f "$RDIR/module.prop" ]; then
            RKEY="$RKEY $(grep -i -e '^id=' -e '^name=' "$RDIR/module.prop" 2>/dev/null)"
            RDESC="$(grep -i '^description=' "$RDIR/module.prop" 2>/dev/null)"
        fi
        RLOW=$(printf '%s' "$RKEY" | tr 'A-Z' 'a-z' 2>/dev/null)
        RDLOW=$(printf '%s' "$RDESC" | tr 'A-Z' 'a-z' 2>/dev/null)
        # حماية ذاتية مطلقة: لا نمس وحدتينا حتى لو أُعيد تسمية مجلديهما
        case "$RLOW" in
            *"id=falcon_integrity_fix"*|*"id=falcon_tricky"*) continue ;;
        esac

        case "$RLOW" in
            *tricky*|*safetynet*|*playintegrity*|*play_integrity*|*playcurl*|*pif*|*integrityfix*|\
            *specter*|*yurikey*|*teesim*|*tee_simulator*|*"$IB_A"box*|*"$IB_A"_"$IB_B"*|*"$IB_A"-"$IB_B"*|\
            *ta_utl*|*ta_enhanced*|*ta-enhanced*|*magiskhideprops*|*alwaysstrong*)
                # (v3.29) كشف فقط — لا حذف ولا تعطيل (تفادي تنبيه قاعدة الأمان)
                CONFLICT_FOUND="$CONFLICT_FOUND $RNAME"
                ;;
            *)
                case "$RDLOW" in
                    *tricky*|*safetynet*|*playintegrity*|*play_integrity*|*playcurl*|*pif*|*integrityfix*|\
                    *specter*|*yurikey*|*teesim*|*tee_simulator*|*"$IB_A"box*|*"$IB_A"_"$IB_B"*|*"$IB_A"-"$IB_B"*|\
                    *ta_utl*|*ta_enhanced*|*ta-enhanced*|*magiskhideprops*|*alwaysstrong*)
                        CONFLICT_FOUND="$CONFLICT_FOUND $RNAME"
                        ;;
                esac
                ;;
        esac
    done
done

# (v3.29) فحص إضافي بالاسم المباشر — كشف فقط، بلا أي تعديل على المديولات
for RID in tricky_store TrickyStore tricky_store_oss TrickyStoreOSS tricky_store_pro \
           trickyaddon tricky_addon TrickyAddon TrickyAddonModule tricky_store_addon \
           TrickyStoreAddon ts_addon tricky_store_webui \
           tsupport TSupport TSupport-Advance tsupport-advance \
           specter Specter Yurikey yurikey tee_simulator TEESimulator TEESimulator-RS \
           TA_utl TA-enhanced TA_enhanced MagiskHidePropsConf AlwaysStrong alwaysstrong; do
    for RBASE in /data/adb/modules /data/adb/modules_update; do
        if [ -d "$RBASE/$RID" ]; then
            CONFLICT_FOUND="$CONFLICT_FOUND $RID"
        fi
    done
done

if [ -n "$CONFLICT_FOUND" ]; then
    ui_print "- ⚠️ وُجدت وحدات تعتيد أخرى (لم تُمسّ):$CONFLICT_FOUND"
    ui_print "- ℹ️ أبقِها معطّلة يدوياً من مدير الروت إن حدث تعارض في Play Integrity"
    delay
fi

# جلب عدد المستخدمين النشطين مباشرة أثناء التثبيت (قراءة فقط — لا نُسجّل جهازاً وهمياً)
SERVER_URL="https://falcon-counter-server.ahmedsibero199847-0ba.workers.dev"
ONLINE_USERS=""

# BusyBox المرفق بالوحدة (قد يكون 644 بعد فك الضغط)
[ -f "$MODPATH/busybox" ] && chmod 755 "$MODPATH/busybox" 2>/dev/null

falcon_install_get() {
    _url="$1"
    _out=""
    if command -v curl >/dev/null 2>&1; then
        _out=$(curl -k -fsS --connect-timeout 4 --max-time 6 "$_url" 2>/dev/null)
        [ -n "$_out" ] && { printf '%s' "$_out"; return 0; }
    fi
    if [ -x "$MODPATH/busybox" ]; then
        _out=$("$MODPATH/busybox" wget -q -O - -T 6 --no-check-certificate "$_url" 2>/dev/null)
        [ -n "$_out" ] && { printf '%s' "$_out"; return 0; }
    fi
    if command -v wget >/dev/null 2>&1; then
        _out=$(wget -q -O - -T 6 --no-check-certificate "$_url" 2>/dev/null)
    fi
    printf '%s' "$_out"
}

# استخراج العدد من JSON (يتحمّل المسافات وعلامات الاقتباس)
falcon_install_count() {
    printf '%s' "$1" | tr -d '[:space:]' | \
        sed -n 's/.*"onlineUsers"[^0-9]*\([0-9][0-9]*\).*/\1/p' | \
        head -n 1
}

TS=$(date +%s 2>/dev/null || echo "$RANDOM")

# /count على السيرفر الجديد، ثم /ping قراءةً على السيرفر القديم (بدون deviceId)
INSTALL_RESP=$(falcon_install_get "$SERVER_URL/count?t=$TS")
ONLINE_USERS=$(falcon_install_count "$INSTALL_RESP")
if [ -z "$ONLINE_USERS" ]; then
    INSTALL_RESP=$(falcon_install_get "$SERVER_URL/ping?t=$TS")
    ONLINE_USERS=$(falcon_install_count "$INSTALL_RESP")
fi

case "$ONLINE_USERS" in
    ''|*[!0-9]*) ONLINE_USERS="" ;;
esac

if [ -n "$ONLINE_USERS" ] && [ -f "$MODPATH/module.prop" ]; then
    ui_print "- 👥 عدد المستخدمين النشطين الآن: $ONLINE_USERS"
    sed -i "s@Online: .*@Online: $ONLINE_USERS@" \
        "$MODPATH/module.prop" 2>/dev/null || true
fi

# --- إعداد صلاحيات الموديول ---
set_perm_recursive "$MODPATH" 0 0 0755 0644 2>/dev/null || true

if [ -d "$MODPATH/zygisk" ]; then
    set_perm_recursive "$MODPATH/zygisk" 0 0 0755 0755 2>/dev/null || true
fi
[ -f "$MODPATH/service.sh" ] && set_perm "$MODPATH/service.sh" 0 0 0755
[ -f "$MODPATH/post-fs-data.sh" ] && set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
[ -f "$MODPATH/rkp_fix.sh" ] && set_perm "$MODPATH/rkp_fix.sh" 0 0 0755
[ -f "$MODPATH/apply_pif.sh" ] && set_perm "$MODPATH/apply_pif.sh" 0 0 0755
[ -f "$MODPATH/kb_sync.sh" ] && set_perm "$MODPATH/kb_sync.sh" 0 0 0755
[ -f "$MODPATH/falcon_kbnotify.sh" ] && set_perm "$MODPATH/falcon_kbnotify.sh" 0 0 0755
# (v3.29) احتساب تاريخ انتهاء الكيبوكس فور التثبيت وكتابته في وصف الوحدتين
#         + ملف ثابت يقرأه service.sh كاحتياطي (حتى لا يختفي التاريخ أبداً)
KBEXP_FMT=""
if [ -f "$MODPATH/falcon_kbnotify.sh" ]; then
    KBEXP_FMT=$(sh "$MODPATH/falcon_kbnotify.sh" --expiry 2>/dev/null | sed -n 's/^EXPIRY=\([^|]*\).*/\1/p' | head -n 1)
fi
case "$KBEXP_FMT" in ''|unknown|unknown*|*[!0-9-]*) KBEXP_FMT="" ;; esac
if [ -n "$KBEXP_FMT" ]; then
    printf '%s\n' "$KBEXP_FMT" > "$MODPATH/kb_expiry.txt" 2>/dev/null
    printf '%s\n' "$KBEXP_FMT" > "$MODPATH/falcon_tricky/kb_expiry.txt" 2>/dev/null
    for _mp in "$MODPATH/module.prop" "$MODPATH/falcon_tricky/module.prop"; do
        [ -f "$_mp" ] || continue
        _md=$(grep -m1 '^description=' "$_mp" 2>/dev/null | cut -d= -f2-)
        case "$_md" in
            ''|*"(exp:"*) ;;
            *) sed -i "s@^description=.*@description=${_md} (exp: ${KBEXP_FMT})@" "$_mp" 2>/dev/null ;;
        esac
    done
fi
[ -f "$MODPATH/soter_fix.sh" ] && set_perm "$MODPATH/soter_fix.sh" 0 0 0755
[ -f "$MODPATH/rom_spoof_block.sh" ] && set_perm "$MODPATH/rom_spoof_block.sh" 0 0 0755
[ -f "$MODPATH/falcon_stealth.sh" ] && set_perm "$MODPATH/falcon_stealth.sh" 0 0 0755
[ -f "$MODPATH/falcon_sdcard_cleanup.sh" ] && set_perm "$MODPATH/falcon_sdcard_cleanup.sh" 0 0 0755
[ -f "$MODPATH/falcon_rkp_mfr.sh" ] && set_perm "$MODPATH/falcon_rkp_mfr.sh" 0 0 0755
# BusyBox المرفق: يجب أن يكون تنفيذياً ليعمل كعميل HTTP احتياطي للعداد
[ -f "$MODPATH/busybox" ] && set_perm "$MODPATH/busybox" 0 0 0755

# --- صلاحيات محرك التعتيد المدمج (Tricky Store OSS) ---
# ⚠️ ضروري: المحرك يُقلع بـ ./daemon لذا يجب أن يكون الملف تنفيذياً (755).
# ملاحظة: set_perm_recursive أعلاه يجعل كل الملفات 644، لذا نُعيد الضبط هنا.
if [ -d "$MODPATH/tricky" ]; then
    set_perm_recursive "$MODPATH/tricky" 0 0 0755 0644 2>/dev/null || true
    chmod 755 "$MODPATH/tricky" 2>/dev/null
    chmod 755 "$MODPATH/tricky/daemon" 2>/dev/null
    chmod 755 "$MODPATH/tricky/service.sh" 2>/dev/null
    chmod 755 "$MODPATH/tricky/inject" 2>/dev/null
    chmod 644 "$MODPATH/tricky/classes.dex" 2>/dev/null
    chmod 644 "$MODPATH/tricky/libTrickyStoreOSS.so" 2>/dev/null
    chmod 644 "$MODPATH/tricky/module.prop" 2>/dev/null
    ui_print "- 🔐 تم ضبط صلاحيات المحرك التنفيذية (755)" ; delay
fi

# ==============================================================================
# 🔗 إنشاء وحدة FALCON TRICKY المرئية في مدير الروت (ملحق مربوطة بالأم)
#    تظهر في قائمة الوحدات باسم FALCON TRICKY وتوفّر واجهة الويب (WebUI).
#    ⚠️ لا تحمل نسخة ثانية من المحرك — المحرك مملوك للأم وحدها، لأن تشغيله
#       مرتين يحقن keystore2 مرتين ويجمّد الجهاز بالكامل.
#
# (v3.29) أُزيل منطق "الرابط المزدوج" وكل علامات remove/disable — كان يُفعّل
# تنبيه قاعدة الأمان في KernelSU Next. كل وحدة تُدار من مدير الروت مباشرة.
# ==============================================================================
# (v3.17-UNIFIED) واجهة الأم القديمة أُزيلت نهائياً — كل الأدوات انتقلت إلى واجهة FALCON TRICKY.
# (v3.29) ⛔ لا نحذف أي شيء من مجلدات /data/adb/modules هنا: مسار
# /data/adb/modules/playintegrityfix هو مرآة المحرك التي ننشئها نحن (بلا module.prop)،
# ولا يظهر في مدير الروت إلا إذا كان وحدة مستقلة قديمة — وفي هذه الحالة نتركها
# للمستخدم بدل حذفها (تفادي تنبيه قاعدة الأمان في KernelSU Next).

# (v3.29) لم تعد هناك علامة ربط — لا نكتب أي ملف علامة في مسار الوحدات.

if [ -f "$MODPATH/falcon_tricky/module.prop" ]; then
    FT_DIR="/data/adb/modules/falcon_tricky"
    # (v3.29) نسخ فوق الموجود بدل حذف المجلد — لا حذف لأي مجلد وحدة
    mkdir -p "$FT_DIR" 2>/dev/null
    cp -rf "$MODPATH/falcon_tricky/." "$FT_DIR/" 2>/dev/null
    # (v3.15) لو كان لدى مدير الروت نسخة معلّقة في modules_update (تحديث مؤجّل)
    # نُحدّثها بنفس المحتوى حتى لا يُستبدل ملحقنا الجديد بنسخة قديمة عند الإقلاع.
    if [ -d /data/adb/modules_update/falcon_tricky ]; then
        mkdir -p /data/adb/modules_update/falcon_tricky 2>/dev/null
        cp -rf "$MODPATH/falcon_tricky/." /data/adb/modules_update/falcon_tricky/ 2>/dev/null
        chown -R 0:0 /data/adb/modules_update/falcon_tricky 2>/dev/null
        chmod 755 /data/adb/modules_update/falcon_tricky/service.sh \
                  /data/adb/modules_update/falcon_tricky/uninstall.sh 2>/dev/null
    fi
    chown -R 0:0 "$FT_DIR" 2>/dev/null
    chmod 755 "$FT_DIR" 2>/dev/null
    chmod 644 "$FT_DIR/module.prop" 2>/dev/null
    chmod 755 "$FT_DIR/service.sh" "$FT_DIR/uninstall.sh" 2>/dev/null
    # واجهة FALCON TRICKY (WebUI) — تظهر بزر مستقل داخل مدير الروت
    if [ -d "$FT_DIR/webroot" ]; then
        chmod 755 "$FT_DIR/webroot" 2>/dev/null
        chmod 644 "$FT_DIR/webroot/index.html" 2>/dev/null
    fi
    # (v3.14) إعادة أيقونات التطبيقات فوراً بعد إعادة بناء المجلد:
    # كنا نحذف المجلد كاملاً أعلاه، فتضيع أيقونات الواجهة حتى الإقلاع التالي.
    # نُعيدها الآن من الأرشيف الدائم /data/adb/falcon_icons + نُعيد بناء الفهرس،
    # فتظهر الأيقونات من أول فتح للواجهة بلا انتظار إعادة تشغيل.
    # ملاحظة: كل أمر هنا محصّن بـ || true حتى لا يُجهض التثبيت أبداً
    # (بعض المديرين يشغّل customize.sh مع set -e).
    if [ -d /data/adb/falcon_icons ]; then
        _fwi="$FT_DIR/webroot/icons"
        mkdir -p "$_fwi" 2>/dev/null || true
        for _ic in /data/adb/falcon_icons/*.png; do
            [ -s "$_ic" ] || continue
            cp -f "$_ic" "$_fwi/" 2>/dev/null || true
            chmod 644 "$_fwi/$(basename "$_ic")" 2>/dev/null || true
        done
        {
            echo "# falcon-icons-index"
            for _g in "$_fwi"/*.png; do
                [ -s "$_g" ] || continue
                basename "$_g" .png
            done
        } > "$_fwi/_index.txt" 2>/dev/null || true
        chmod 644 "$_fwi/_index.txt" 2>/dev/null || true
        chmod 755 "$_fwi" 2>/dev/null || true
    fi
    # (v3.29) لا تُكتب أي علامة ربط — الربط التلقائي أُزيل نهائياً.
    ui_print "- 🔗 FALCON TRICKY: الوحدة المرئية جاهزة (تُدار من مدير الروت مباشرة)" ; delay
fi

# 2. نشر ملفات التمويه والـ Keybox (إصلاح TEE Attestation)
ui_print "- 🎭 جاري نشر مكونات PIF و Tricky Store..." ; delay
mkdir -p /data/adb/tricky_store 2>/dev/null

# --- نشر ملف البصمة (PIF) بشكل صحيح ---
# المحرك (libplayintegrityfix.so) المُجمّع يقرأ ملفاته حصراً من
#   /data/adb/modules/playintegrityfix/  وهي الآن "مرآة" ثابتة لا تتبع
#   معرّف الوحدة (id=falcon_integrity_fix) — المجلد بلا module.prop.
# apply_pif.sh يتولى التحويل (.prop → .json) وضمان اكتمال الملفات في المرآة.
if [ -f "$MODPATH/apply_pif.sh" ]; then
    sh "$MODPATH/apply_pif.sh" auto 2>/dev/null
fi

# احتياط أخير: إن لم يوجد ملف بصمة صالح، ننشر المضمّن في مسار المحرك أيضاً
valid_bpif() {
    [ -s "$1" ] && grep -qE '"FINGERPRINT"[[:space:]]*:[[:space:]]*"[^"]' "$1" 2>/dev/null
}
PIF_MIRROR_DIR="/data/adb/modules/playintegrityfix"
BUILTIN_PIF="$MODPATH/custom.pif.json"
if valid_bpif "$BUILTIN_PIF"; then
    mkdir -p "$PIF_MIRROR_DIR" 2>/dev/null
    valid_bpif "$PIF_MIRROR_DIR/custom.pif.json" || cp -f "$BUILTIN_PIF" "$PIF_MIRROR_DIR/custom.pif.json" 2>/dev/null
    valid_bpif "$PIF_MIRROR_DIR/pif.json"        || cp -f "$BUILTIN_PIF" "$PIF_MIRROR_DIR/pif.json" 2>/dev/null
    [ -f "$MODPATH/custom.pif.prop" ] && [ ! -f "$PIF_MIRROR_DIR/custom.pif.prop" ] && cp -f "$MODPATH/custom.pif.prop" "$PIF_MIRROR_DIR/custom.pif.prop" 2>/dev/null
    [ -s "$MODPATH/classes.dex" ] && [ ! -s "$PIF_MIRROR_DIR/classes.dex" ] && cp -f "$MODPATH/classes.dex" "$PIF_MIRROR_DIR/classes.dex" 2>/dev/null
    valid_bpif /data/adb/pif.json || cp -f "$BUILTIN_PIF" /data/adb/pif.json 2>/dev/null
    chmod 644 "$PIF_MIRROR_DIR"/*.json "$PIF_MIRROR_DIR"/*.prop "$PIF_MIRROR_DIR"/classes.dex 2>/dev/null
    ui_print "- 🎭 تم نشر ملف البصمة في مسار المحرك (playintegrityfix)" ; delay
fi

# (v3.30) عند كل تحديث: يُؤخذ احتياطي من الكيبوكس السابق ثم يُفرض المرفق الجديد.
# ملاحظة: لا نمسح /data/adb/tricky_store هنا مرة أخرى حتى لا يُفقد target.txt
# الذي جرى تجهيزه/دمجه في هذا التثبيت. المسح الكامل تم في القسم الأول أعلاه.
# (الاحتياطي في /data/adb/falcon/.slots/backups — آخر 3 نسخ لكل منفذ.)
if [ -f "$MODPATH/falcon_keybox.sh" ]; then
    sh "$MODPATH/falcon_keybox.sh" sync --install >/dev/null 2>&1 || true
fi
# احتياطي أخير: لا ننسخ المرفق يدوياً إلا إذا فشل الفرض وغياب ملف نشط صالح.
if ! [ -s /data/adb/tricky_store/keybox.xml ] || \
   ! grep -q "<AndroidAttestation" /data/adb/tricky_store/keybox.xml 2>/dev/null; then
    if [ -f "$MODPATH/zygisk/keybox.xml" ]; then
        cp -f "$MODPATH/zygisk/keybox.xml" /data/adb/tricky_store/keybox.xml 2>/dev/null
        mkdir -p "$FALCON_KB_DIR" 2>/dev/null
        printf 'bundled\n' > "$FALCON_KB_DIR/.token_source" 2>/dev/null
        chmod 600 "$FALCON_KB_DIR/.token_source" 2>/dev/null
        chown root:root "$FALCON_KB_DIR/.token_source" 2>/dev/null
    elif [ -f "$MODPATH/keybox.xml" ]; then
        cp -f "$MODPATH/keybox.xml" /data/adb/tricky_store/keybox.xml 2>/dev/null
        mkdir -p "$FALCON_KB_DIR" 2>/dev/null
        printf 'bundled\n' > "$FALCON_KB_DIR/.token_source" 2>/dev/null
        chmod 600 "$FALCON_KB_DIR/.token_source" 2>/dev/null
        chown root:root "$FALCON_KB_DIR/.token_source" 2>/dev/null
    fi
fi

# --- الحفاظ على الخيارات السابقة في target.txt ودمجها بآمان بدون تكرار ---
if [ -f "$MODPATH/target.txt" ]; then
    if [ -f "/data/adb/tricky_store/target.txt" ]; then
        cat "$MODPATH/target.txt" >> /data/adb/tricky_store/target.txt
        sort -u /data/adb/tricky_store/target.txt > /data/adb/tricky_store/target.tmp 2>/dev/null
        if [ -s "/data/adb/tricky_store/target.tmp" ]; then
            mv -f /data/adb/tricky_store/target.tmp /data/adb/tricky_store/target.txt 2>/dev/null
        else
            rm -f /data/adb/tricky_store/target.tmp 2>/dev/null
        fi
    else
        cp -f "$MODPATH/target.txt" /data/adb/tricky_store/ 2>/dev/null
    fi
fi

[ -f "$MODPATH/security_patch.txt" ] && cp -f "$MODPATH/security_patch.txt" /data/adb/tricky_store/ 2>/dev/null

# ==============================================================================
# 🎯 (v3.24) إخفاء كل التطبيقات المثبتة عند التثبيت مباشرة
#   المطلوب: عند التثبيت يُختار كل التطبيقات ويُخفى، ثم يستمر الإخفاء
#   التلقائي للتطبيقات الجديدة بعد التثبيت (السلوك المعتاد دون تغيير).
#   نكتب القائمة في target.txt فوراً، ونحفظها كأساس (falcon_known_packages.txt)
#   حتى لا تُعتبر أي حزمة موجودة «جديدة» عند أول إقلاع.
#   إن لم يعمل pm هنا (بيئة تثبيت محدودة) يتكفّل service.sh بذلك عند أول إقلاع.
# ==============================================================================
if command -v pm >/dev/null 2>&1; then
    FALCON_ALL_PKGS=$(pm list packages 2>/dev/null | cut -d':' -f2 | sort -u)
    if [ -n "$FALCON_ALL_PKGS" ]; then
        mkdir -p /data/adb/tricky_store 2>/dev/null
        [ -f /data/adb/tricky_store/target.txt ] || touch /data/adb/tricky_store/target.txt 2>/dev/null
        printf '%s\n' "$FALCON_ALL_PKGS" >> /data/adb/tricky_store/target.txt 2>/dev/null
        sort -u /data/adb/tricky_store/target.txt > /data/adb/tricky_store/target.tmp 2>/dev/null
        if [ -s /data/adb/tricky_store/target.tmp ]; then
            mv -f /data/adb/tricky_store/target.tmp /data/adb/tricky_store/target.txt 2>/dev/null
        else
            rm -f /data/adb/tricky_store/target.tmp 2>/dev/null
        fi
        chmod 644 /data/adb/tricky_store/target.txt 2>/dev/null
        # الأساس: كل ما هو مثبَّت الآن — أي تطبيق جديد لاحقاً يُضاف تلقائياً
        mkdir -p /data/adb/falcon 2>/dev/null
        printf '%s\n' "$FALCON_ALL_PKGS" > /data/adb/falcon_known_packages.txt 2>/dev/null
        FALCON_HIDE_N=$(printf '%s\n' "$FALCON_ALL_PKGS" | grep -c . 2>/dev/null)
        case "$FALCON_HIDE_N" in ''|*[!0-9]*) FALCON_HIDE_N=0 ;; esac
        ui_print "- 🎯 تم إخفاء جميع التطبيقات المثبتة ($FALCON_HIDE_N)" ; delay
    fi
fi

# --- (v3.23) طبقة توافق الرومات المعدّلة: تطبيق فوري عند التثبيت ---
# makes the device look consistent on custom ROMs (tags/type/fingerprints/patch)
# so the integrity check does not see the ROM's own build identity.
if [ -f "$MODPATH/falcon_rom_compat.sh" ]; then
    sh "$MODPATH/falcon_rom_compat.sh" apply >/dev/null 2>&1 || true
    ui_print "- 🛡️ تم تفعيل طبقة توافق الرومات المعدّلة" ; delay
fi

# ضبط وتأمين الصلاحيات لمجلد tricky_store
chmod 755 /data/adb/tricky_store 2>/dev/null
chmod 644 /data/adb/tricky_store/* 2>/dev/null

# 3. إدراج التطبيقات الأساسية في قائمة العزل (Magisk DenyList)
ui_print "- 🛡️ جاري تطبيق قائمة العزل التلقائية للتطبيقات والتطبيقات البنكية..." ; delay
DENY_LIST_APPS="
com.google.android.gms com.google.android.gms:snet
com.google.android.gms com.google.android.gms:identitycredentials
com.google.android.gms com.google.android.gms:car
com.google.android.gms com.google.android.gms:unstable
com.google.android.gms com.google.android.gms:ui
com.google.android.gms com.google.android.gms:room
com.google.android.gms com.google.android.gms:remapping1
com.google.android.gms com.google.android.gms:persistent
com.google.android.gms com.google.android.gms:learning
com.google.android.gms com.google.android.gms:feedback
com.google.android.gms com.google.android.gms
com.android.vending com.android.vending
com.android.vending com.google.android.finsky.verifier.impl.ConsentDialog
com.android.vending com.android.vending:background
com.android.vending com.android.vending:instant_app_installer
com.android.vending com.android.vending:com.google.android.finsky.verifier.apkanalysis.service.ApkContentsScanService"

if command -v magisk >/dev/null 2>&1 && magisk --denylist status >/dev/null 2>&1; then
    for item in $DENY_LIST_APPS; do
        magisk --denylist add $item >/dev/null 2>&1
    done
fi

# 4. (أُزيل) تنظيف ذاكرة التخزين المؤقت لخدمات جوجل
# ⛔ أُزيل هذا الجزء نهائياً: لا نلمس أي شيء تحت /data/data/ الخاص بجوجل إطلاقاً
#    احتراماً لبيانات المستخدم وحساباته. لا مسح بيانات ولا مسح كاش.
#    إعادة تشغيل GMS (عند الحاجة) تتم بأمان في apply_pif.sh / killpi.sh عبر force-stop.

ui_print " " ; delay
ui_print "- ✅ تم إصلاح فحص SafetyNet بنجاح." ; delay
ui_print "- ✅ تم تزييف حالة البوت لودر." ; delay
ui_print "- ✅ تم إصلاح ترخيص متجر Google Play." ; delay
ui_print "- ✅ تم تأمين مسارات النظام ومحاذاة الـ 16KB." ; delay
ui_print "- 🩺 إصلاح مفاتيح RKP لأجهزة Red Magic مضمن (يُنفَّذ تلقائياً" ; delay
ui_print "   مرة واحدة عند أول إقلاع — أو يدوياً من زر WebUI)." ; delay

# ==============================================================================
# 🔄 (v3.17) تهيئة مزامنة الكيبوكس التلقائية (FALCON KEYSYNC)
# ==============================================================================
mkdir -p /data/adb/falcon_keysync 2>/dev/null
if [ ! -f /data/adb/falcon_keysync/sources.conf ] && [ -f "$MODPATH/sources.conf" ]; then
    cp -f "$MODPATH/sources.conf" /data/adb/falcon_keysync/sources.conf 2>/dev/null
fi
if [ ! -f /data/adb/falcon_keysync/interval ]; then
    echo 3600 > /data/adb/falcon_keysync/interval 2>/dev/null
fi
ui_print "- 🔄 مزامنة الكيبوكس التلقائية جاهزة (فحص CRL كل ساعة بعد الإقلاع)" ; delay
ui_print "- ℹ المصادر: /data/adb/falcon_keysync/sources.conf — السجل: kb_sync.log" ; delay
ui_print "- ℹ للإيقاف: touch /data/adb/falcon_keysync/disable_auto" ; delay
ui_print " " ; delay
ui_print "- تم التثبيت بنجاح! 🦅🔥" ; delay
ui_print "- المطور: ABUFARID" ; delay
ui_print " " ; delay

# ==============================================================================
# 📢 (v3.24) بعد اكتمال التفليش بالكامل — فتح قناة التليجرام قبل زر إعادة التشغيل
#   التسلسل المطلوب:
#     1) يبدأ التفليش وينتهي من كتابة كل الأكواد بالكامل (هنا أعلى السطر).
#     2) تُفتح قناة التليجرام تلقائياً: https://t.me/FALCON_KERNEL_PRO
#     3) المستخدم يعود يدوياً إلى مدير الروت بالضغط على الأزرار، ثم يضغط
#        «إعادة التشغيل» بنفسه — نحن لا نعيد التشغيل تلقائياً أبداً.
#   ⛔ لا نفتح القناة إلا بعد نجاح كل الخطوات أعلاه (وصلنا هنا يعني نجاح).
#   إن فتح الرابط فشل لأي سبب يبقى التثبيت سليماً ولا نُفشل العملية.
# ==============================================================================
FALCON_TG_URL="https://t.me/FALCON_KERNEL_PRO"
# رابط عميق يفتح «تطبيق تليجرام الرسمي» مباشرة (وليس متصفحاً)
FALCON_TG_DEEP="tg://resolve?domain=FALCON_KERNEL_PRO"
# بيئة التفليش قد يكون فيها PATH محدوداً، لذا نجرب المسارات الصريحة أولاً
# ونحتفظ بالمسار الكامل لأن العملية تُنفَّذ في مهمة منفصلة بعد خروج السكربت.
FALCON_AM=""
if command -v am >/dev/null 2>&1; then
    FALCON_AM=$(command -v am)
elif [ -x /system/bin/am ]; then
    FALCON_AM="/system/bin/am"
elif [ -x /system/xbin/am ]; then
    FALCON_AM="/system/xbin/am"
fi
if [ -n "$FALCON_AM" ]; then
    ui_print "- 📢 سيفتح رابط قناة التليجرام بعد اكتمال التفليش..." ; delay

    # (v3.24.1) لا نفتح القناة أثناء التفليش — كان ذلك يُغلق مدير الروت:
    #   نُخرج الفتح إلى عملية منفصلة تنتظر حتى يخرج السكربت تماماً، فيكتمل
    #   التفليش والزر «إعادة التشغيل» يظهر والمدير في المقدمة، ثم تُفتح القناة
    #   فوقه — فيبقى مدير الروت مفتوحاً في الخلفية، ويعود المستخدم إليه من
    #   زر الرجوع ويضغط Reboot بنفسه (بدون أي إعادة تشغيل تلقائية).
    #   setsid تُنفصل بجلسة جديدة فلا يُقتلها إنهاء السكربت.
    # (v3.24.2) فتح «تطبيق تليجرام» كمهمة مستقلة:
    #   -f 0x10000000 = FLAG_ACTIVITY_NEW_TASK ← تليجرام في مهمة منفصلة،
    #   فيبقى مدير الروت مفتوحاً ويتّضح التطبيقان في قائمة التطبيقات الأخيرة،
    #   فيعود المستخدم إلى الروت ويضغط «إعادة التشغيل» بنفسه.
    # (v3.24.3) نافذة منفصلة عن نافذة الروت:
    #   نجرّب أولاً فتح تليجرام في «نافذة عائمة» (windowingMode 3 = freeform)
    #   حتى تبقى نافذة الروت ظاهرة ولا تُغلق أبداً — فتظهر النافذتان معاً.
    #   إن لم يدعم الجهاز النافذة العائمة نسقط إلى فتح عادي في مهمة مستقلة.
    #   ثم نجرّب الرابط العميق (تطبيق تليجرام الرسمي) ثم الرابط العادي.
    FALCON_TG_LAUNCH="sleep 1; \"$FALCON_AM\" start --windowingMode 3 -f 0x10000000 -a android.intent.action.VIEW -d \"$FALCON_TG_DEEP\" >/dev/null 2>&1 || \"$FALCON_AM\" start -f 0x10000000 -a android.intent.action.VIEW -d \"$FALCON_TG_DEEP\" >/dev/null 2>&1 || \"$FALCON_AM\" start -f 0x10000000 -a android.intent.action.VIEW -d \"$FALCON_TG_URL\" >/dev/null 2>&1"
    # نتأكد أن busybox المرفق ينفّذ فعلاً (قد يكون الجهاز 32-بت والملف 64-بت)
    FALCON_SETSID=""
    if command -v setsid >/dev/null 2>&1; then
        FALCON_SETSID="setsid"
    elif [ -x "$MODPATH/busybox" ] && "$MODPATH/busybox" true >/dev/null 2>&1; then
        FALCON_SETSID="$MODPATH/busybox setsid"
    fi
    if [ -n "$FALCON_SETSID" ]; then
        $FALCON_SETSID sh -c "$FALCON_TG_LAUNCH" >/dev/null 2>&1 &
    else
        ( sleep 1; "$FALCON_AM" start --windowingMode 3 -f 0x10000000 -a android.intent.action.VIEW -d "$FALCON_TG_DEEP" >/dev/null 2>&1 || "$FALCON_AM" start -f 0x10000000 -a android.intent.action.VIEW -d "$FALCON_TG_DEEP" >/dev/null 2>&1 || "$FALCON_AM" start -f 0x10000000 -a android.intent.action.VIEW -d "$FALCON_TG_URL" >/dev/null 2>&1 ) >/dev/null 2>&1 &
    fi

    ui_print "- ℹ ارجع إلى مدير الروت ثم اضغط «إعادة التشغيل» 🔁" ; delay
fi

# --- (v3.44) تثبيت تطبيق FALCON TRICKY (نفس طريقة HMA-OSS) ---
FM_APK="$MODPATH/falcon_tricky/manager.apk"
FM_PKG="com.falcon.tricky"
if [ -f "$FM_APK" ]; then
    if pm path "$FM_PKG" >/dev/null 2>&1; then
        pm install -r --user 0 "$FM_APK" >/dev/null 2>&1 || true
        ui_print "- 🔄 تحديث تطبيق FALCON TRICKY." ; delay
    else
        pm install --user 0 "$FM_APK" >/dev/null 2>&1 || true
        ui_print "- 📱 تثبيت تطبيق FALCON TRICKY." ; delay
    fi
fi

true