# FALCON INTEGRITY FIX

إضافة روت (Magisk / KernelSU / KernelSU Next / APatch) تجمع نصفين في وحدة واحدة:

- **FALCON TRICKY** — محرك تعتيد TEE (TEESimulator-RS) + كيبوكس مرفق + واجهة WebUI كاملة.
- **Play Integrity** — تزييف بصمة الجهاز (PlayIntegrityFork) لتجاوز فحص Play Integrity.

- المطور: **ABUFRID**
- تلجرام: `@FALCON_KERNEL`
- القناة: https://t.me/FALCON_KERNEL_PRO

## الإصدار

`v1.7` — `versionCode 8`

## الميزات

- محرك تعتيد TEE يقدّم شهادات keystore موقّعة بالكيبوكس للتطبيقات المستهدفة.
- واجهة FALCON TRICKY الكاملة: إدارة قائمة التطبيقات المخفية، استيراد الكيبوكس، فحص الإبطال (CRL)،
  إصلاح RKP/SOTER، تحديث البصمة، منافذ الكيبوكس، والتشخيص — بأكثر من 240 لغة.
- دعم 32-بت و64-بت: تُطابَق مكتبات المحرك مع معمارية `keystore2` الفعلية عند التشغيل.
- حذف أي وحدة من `falcon_integrity_fix` أو `falcon_tricky` يحذف الأخرى تلقائياً.
- مراقب يحمي المحرك ويعيد تشغيله خلال ثوانٍ إن توقف، مع حماية من قاتل الذاكرة.
- `revive()`: استرجاع الكيبوكس الاحتياطي وإعادة حقن `keystore2` وانتظار عودته عند موت المحرك.
- مراقب هادئ (v1.7): فحص كل 120 ثانية — المحرك الميت يُعاد تشغيله بـ`attest_start` وحده بلا قتل `keystore2`، و`revive()` للحالات الحرجة فقط.
- حلّال `ro.boot.vbmeta.digest` بالكاش: قيمة 64-hex حقيقية ثابتة بين الإقلاعات بدل `0000…` بعد فك القفل.
- تعطيل الوحدات المتعارضة تلقائياً (TrickyStore، TEESimulator، PIF، playcurl، Yurikey، specter…) عند التثبيت وكل إقلاع.
- تعطيل `spoofVendingFinger` تلقائياً على Android 10–12L (SDK ≤ 32) في الإقلاع ومنطق التطبيق والتحديث.
- Action تلقائي أول إقلاع بعد التثبيت/التحديث (`.bootstrapped`) + إخفاء مجلدات الريكفري من `/sdcard` + تنظيف logcat/ANR/tombstones.
- بطاقة حية في مدير الروت: الكيبوكس | Zygisk | البوت لودر مموّه | المتصلون + فحص ذاتي (`OK` / `E_TGT` / `E_KB` / `E_KS`).
- إخفاء كل التطبيقات المثبتة تلقائياً عند التثبيت، مع إخفاء أي تطبيق جديد يُثبَّت لاحقاً.
- إصلاح مسار سامسونج: بناء قائمة الإخفاء من `/data/system/packages.list` + `pm` بمهلة، وضبط خصائص verified boot / warranty تلقائياً.
- تشخيص تلقائي: عند أي خطأ يُرسل الجهاز تقرير حالته للمطور مباشرة (بدون أي قناة تلجرام).
- فحص التحديث داخل مدير الروت: يظهر إشعار تحديث للإضافة تلقائياً عند صدور إصدار جديد (`updateJson`).

## البنية

```
module\                 الوحدة الأم falcon_integrity_fix
├── customize.sh        المُثبّت (ينشر المحرك والواجهة والأدوات)
├── post-fs-data.sh     خصائص الإقلاع + تجهيز PIF
├── service.sh          تشغيل الخدمات + الإخفاء التلقائي + البطاقة الحية
├── pif_deploy.sh       نشر نصف Play Integrity
├── falcon_keybox.sh, kb_sync.sh, falcon_kbcheck.sh, rkp_fix.sh, …
└── engine_module\      وحدة FALCON TRICKY falcon_tricky
    ├── webroot\        واجهة WebUI (webui.html + langs + icons)
    ├── daemon, attest.sh, lib\<abi>\
    └── service.sh      تشغيل المحرك + المراقب
```

مسارات التشغيل على الجهاز:

- `/data/adb/modules/falcon_integrity_fix` — الوحدة الأم.
- `/data/adb/modules/falcon_tricky` — وحدة المحرك والواجهة.
- `/data/adb/store_falcon` — إعدادات المحرك (كيبوكس، قائمة الحماية، المفاتيح).

## التثبيت

1. ثبّت الـ ZIP من مدير الروت.
2. أعد التشغيل.
3. افتح FALCON TRICKY من مدير الروت لإدارة التطبيقات المخفية والكيبوكس.

## المتطلبات

- Android 10-17
- Zygisk (ZygiskNext / ReZygisk / NeoZygisk أو Zygisk المدمج)
- ARM 32/64 (يدعم x86 أيضاً للمحرك)

## تنبيه الكيبوكس

الكيبوكس المرفق صالح حتى **2026-12-21** ويجب تجديده قبل ذلك — يمكنك استيراد كيبوكس جديد
من واجهة FALCON TRICKY في أي وقت.
