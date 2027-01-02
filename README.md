# FALCON INTEGRITY FIX

إضافة روت (Magisk / KernelSU / KernelSU Next / APatch) تجمع نصفين في وحدة واحدة:

- **FALCON TRICKY** — محرك تعتيد TEE (TEESimulator-RS) + كيبوكس مرفق + واجهة WebUI كاملة.
- **Play Integrity** — تزييف بصمة الجهاز (PlayIntegrityFork) لتجاوز فحص Play Integrity.

- المطور: **ABUFRID**
- تلجرام: `@FALCON_KERNEL`
- القناة: https://t.me/FALCON_KERNEL_PRO

## الإصدار

`v2.5` — `versionCode 16`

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
- توافق Android 10–17 (v1.8): المراقب والفحص الذاتي واختيار ABI يتعاملان مع `keystore` القديم (Android 10/11) كما مع `keystore2` (Android 12+) — سابقاً كان المراقب يرى محرك 10/11 «غير محقون» ويعيد تشغيله بلا نهاية فيبقى الكيبوكس غير مستخدم.
- استبدال الكيبوكس المرفق قسرياً عند كل تثبيت/تحديث (كان يبقي كيبوكساً قديماً منتهياً أو مُبطلاً إلى الأبد) مع نسخة احتياطية من القديم.
- إصلاح ذاتي لملفات البصمة (v1.9): يُفحص `pif.prop` / `custom.pif.prop` / ملفات JSON قبل الاستخدام — أي ملف مليء بالأصفار أو بلا `FINGERPRINT` يُنحى جانباً (`*.corrupt`) ويُعاد بناؤه من نسخة الوحدة السليمة مع إعادة تشغيل خدمات جوجل، بدل بقاء الفحص على BASIC بلا سبب ظاهر.
- **توافق سامسونج الكامل (v2.0، من الإصدار v3.49 الذي كان يعمل على سامسونج)**:
  - سياسة SELinux موسّعة (`sepolicy.rule`): تسمح لنطاق `keystore` بقراءة `system_file` + `adb_data_file` واتصال socket مع عملية الحقن، ولـ`gmscore_app`/`platform_app` بقراءة ملفات الوحدة — تُطبَّق حيّاً على Magisk في التثبيت والإقلاع والـAction. السياسة الضيّقة السابقة كانت تمنع `keystore2` من قراءة ملفات المحرك على ROMs سامسونج المشدّدة بصمت.
  - تزييف متأخر بعد اكتمال الإقلاع (`boot_props.sh`): يعيد تطبيق `ro.secureboot.lockstate=locked` و`ro.boot.warranty_bit=0` (وقيم vendor) و`ro.boot.fmp_config=1` و`ro.boot.dp_fw_check=1` و`ro.boot.verifiedbootstate=green` و`ro.boot.veritymode=enforcing` — لأن رومات سامسونج تعيد كتابتها بعد `post-fs-data` — مع ضبط الرقعة الأمنية ومسح الخصائص القديمة (`resetprop --compact`).
  - نسخ الكيبوكس النشط إلى كل مسارات المحركات (`kb_mirror.sh`): `/data/adb/store_falcon`، `/data/adb/teesim`، `/data/adb/tricky_store`، `/data/misc/keystore/omk` (مسار سامسونج OMK) مع سياق `system_file` وإزالة `chattr +i`.
  - إدارة Magisk DenyList (`denylist.sh`): إضافة حزم وعمليات جوجل (GMS وكل عملياته، GSF، Play Store) وتطبيقات فحص السلامة إلى القائمة عندما يكون Enforcement مغلقاً فقط — ولا يُلمس مفتاح Enforcement أبداً (v2.4؛ انظر البنود أدناه).
  - تحذير عند تشغيل Zygisk المدمج مع خارجي في آن واحد + حذف `manager.apk` المتبقي من v3.49.
- **تجديد الكيبوكس المرفق (v2.1)**: الكيبوكس محدّث وصالح حتى **2027-01-08 05:52 UTC** — سلسلة الشهادات تتحقق إلى Google Key Attestation CA1، والمفتاح الخاص يطابق المفتاح العام للشهادة، وغير مُبطل في قائمة الإبطال (CRL). أُزيل النص الدخيل الذي كان بين الشهادتين.
- **التحقق من بصمة Canary (v2.1)**: البصمة `google/rango_beta/rango:CANARY/ZP11.261120.006/17159518:user/release-keys` هي أحدث بناء Canary على Google Flash Tool (Canary 202612 — بُني 2026-12-15، انتهاء تقديري 2027-01-26) — أُبقيت بلا تغيير.
- **فحص مضيف Zygisk + KernelSU UAPI (v2.2)**: سكربت `zygisk_host.sh` جديد يفحص — عند التثبيت وزر Action — وجود مضيف Zygisk فعّال (Zygisk Next / ReZygisk / NeoZygisk / Zygisk المدمج)، وإن لم يوجد يطبع **النسخة المتوافقة مع جهازك** بدل رسالة عامة:
  - **Zygisk Next 1.5.4 (2026-12-29) صار يشترط KernelSU UAPI ≥ 7**، بينما أحدث KernelSU Next مستقر (v3.4.2) يعطي **UAPI 5** (UAPI 7 في master فقط، غير مُصدَر بعد) — لذلك تثبيت Zygisk Next 1.5.4 على تلك الأجهزة يفشل بـ `KernelSU UAPI: unknown` ثم `KernelSU UAPI 7 or newer is required` (فشل من مثبّت Zygisk Next نفسه، وليس من FALCON).
  - عندها يطبع المثبّت السبب ورقم UAPI والنسخة الصحيحة: **ثبّت Zygisk Next 1.5.3** (آخر نسخة تتثبت على UAPI 5) أو ReZygisk، ثم أعد التشغيل.
  - FALCON تُثبَّت وتعمل كاملةً (المحرك + الكيبوكس + الواجهة) حتى بدون مضيف Zygisk؛ نصف Play Integrity فقط (تزييف البصمة) هو الذي يحتاج مضيف Zygisk.
- **بطاقة الوحدة الحيّة كما في السابق منذ أول ثانية (v2.3)**: سكربت `card.sh` جديد هو الكاتب الوحيد لوصف الوحدتين بالصيغة القديمة (v3.49) نفسها:
  - الرئيسية: `Keybox OK (exp: 2027-01-08) | 🟢 ZygiskNext v1.5.3 | 🟢 BL Spoofed | 👤 Online: 12`
  - FALCON TRICKY: `⚙️ Engine: Running | Google: 3/3 | 🔑 OK (exp: 2027-01-08)`
  - يُكتب الوصف فور التثبيت (قبل أول إعادة تشغيل — كان المدير يعرض النص الإنجليزي الثابت حتى الإقلاع)، ويُحدَّث عند كل ضغطة Action وكل 20 ثانية من `service.sh` و`engine_module/service.sh`. النص الثابت في `module.prop` صار احتياطياً فقط (سطر عربي قصير).
- **تنزيل Zygisk Next 1.5.3 تلقائياً (v2.3)**: إذا لم يوجد مضيف Zygisk على KernelSU ورقم UAPI أقل من 7 (KernelSU Next المستقر = 5، وZygisk Next 1.5.4 يرفض التثبيت هناك)، ينزّل المثبّت `Zygisk-Next-1.5.3-880-22a1bf5-release.zip` من إصداره الرسمي إلى `/sdcard/Download` (أو `/data/local/tmp` عند تعذّر الكتابة) ويطبع مساره ورسالة عربية: ثبّته من المدير ثم أعد التشغيل.
- **تحديث آمن فوق محرك يعمل (v2.3)**: عند تحديث الوحدة والمحرك نشط تُحذف ملفات `falcon_tricky` القديمة قبل النسخ (تجنّب `Text file busy` عند استبدال `libTEESimulator.so` المكتوب في ذاكرة `keystore2` أو `inject`/`supervisor` العاملين).
- **صلاحيات قراءة الكيبوكس (v2.4)**: مجلد الإعدادات `/data/adb/store_falcon` وكل مسارات الكيبوكس المرآة تصبح `755` والكيبوكس النشط `644` (مالكه `root:root`) — في `post-fs-data.sh` للمحرك، و`revive()`، و`kb_mirror.sh`، والمثبّت، وواجهة WebUI، و`boot_props.sh` — بينما تبقى النسخة الاحتياطية `keybox.xml.bak` خاصة `600`. سابقاً كان المجلد `700` والكيبوكس `600` فيمنع ذلك أي مسار قراءة غير الجذر.
- **قائمة الحماية `target.txt` (v2.4)**:
  - حزم جوجل الأساسية تُكتب دائماً بلاحقة `!` (وضع التوليد — تُبنى سلسلة الشهادات من الكيبوكس حتى لو أبلغ الـTEE الحقيقي عن فشل): `com.google.android.gms!` و`com.google.android.gms.unstable!` و`com.android.vending!` و`com.google.android.gsf!`.
  - تُضاف تطبيقات الدفع/المتاجر المثبتة فقط: Samsung Pay / Samsung Wallet / Galaxy Store / Samsung Checkout / Huawei Wallet / Mi / OnePlus / OPPO / Google Wallet / GPay.
  - البناء (`target_build.sh`) من `/data/system/packages.list` + `pm` بمهلة 5 ثوانٍ، كتابة ذرية، ولا يستبدل قائمة سليمة بقائمة قصيرة (< 50).
  - تُحذف التكرارات المجردة لأسماء جوجل تلقائياً، وفحوصات البطاقة وWebUI والخدمة تقبل اللاحقة `!` / `?`.
  - واجهة WebUI تعيد كتابة الحزم الأربع دائماً بلاحقة `!` (مرة واحدة بلا تكرار) عند أي حفظ للقائمة.
- **Magisk DenyList (v2.4)**: `denylist.sh` يضيف — عند إغلاق Enforcement فقط — أزواج الحزمة/العملية: `com.google.android.gms` (نفسه + `unstable` + `persistent` + `ui` + `:snet`)، `com.google.android.gsf`، `com.android.vending` (نفسه + `:background`)، `com.google.android.gm`، وثلاثة تطبيقات فحص (`rootchecker`، `integritycheck`، `keyattestation`). لا يضيف الموجود ولا يفعّل Enforcement أبداً، ويعمل من `post-fs-data.sh` ومن `service.sh` بعد `sys.boot_completed`، وعلى KernelSU/APatch يخرج بصمت.
- **مزامنة الرقعة الأمنية (v2.4)**: `boot_props.sh` يقرأ `SECURITY_PATCH=` من ملف البصمة الفعّال ويكتبه:
  - في `/data/adb/store_falcon/security_patch.txt` (المسار الصحيح الذي يقرؤه المحرك — كان سابقاً يُكتب في مسار خاطئ) بصيغة `system=` / `vendor=` / `boot=` — فيعيد المحرك تحميله فوراً ويختم به تاريخ التعتيد.
  - في سطر `*.security_patch=` داخل `custom.pif.prop` (يُستبدل أو يُضاف).
  - في الخصائص `ro.build.version.security_patch` و`ro.vendor.build.security_patch` و`ro.system.build.version.security_patch` — بنفس تاريخ البصمة حرفياً دون رفعه.
- **ترتيب حلّ `ro.boot.vbmeta.digest` قبل تشغيل المحرك (v2.5)**: المحرك يجمع بصمة verified boot عند بدئه؛ إن كان الـdigest ما زال `0000…` (بوتلودر مفتوح) لحظة البدء تُخزَّن قيمة صفرية في الشهادة لبقية الإقلاع. الآن يُحلّ الـdigest في `engine_module/service.sh` **قبل** `engine_start` (قيمة صالحة للبوتلودر ← المخزونة ← sha256 لأول 64KB من قسم vbmeta)، ولو حلّ المتحكم المتأخر (بعد 60 ث) قيمةً متأخرة يُحذف `boot_hash.bin` ويُعاد تشغيل المحرك ليلتقطها.
- **تنظيف عند الإزالة (v2.5)**: `uninstall.sh` يزيل أزواج DenyList الاثني عشر التي أضافها (أزواجاً محددة فقط، ولا يلمس مفتاح Enforcement ولا إدخالات المستخدم) ويعيد خصائص تعطيل مزيفات الروم فقط إن كانت ما زالت تحمل القيمة التي كتبها، ويحذف `/data/adb/pif.prop`.
- **وضع لكل تطبيق وكيبوكس لكل تطبيق (v2.5)**:
  - WebUI: زر لكل تطبيق مخفي يبدّل وضع الشهادة: `A` تلقائي ← `!` توليد ← `?` اختراق، وزر كيبوكس يبدّل بين `keybox.xml` وأي كيبوكس إضافي (`kb2.xml`, …).
  - زر «➕ كيبوكس إضافي» يستورد ملف كيبوكس ثانياً من نفس أماكن البحث إلى `/data/adb/store_falcon/kbN.xml` (644) ويُدرج أقسام `[kbN.xml]` في `target.txt` — المحرك يدعمها أصلاً (`getKeyboxFileForUid`).
  - `target_build.sh` يحفظ الاختيارات من `target.txt` القديم عند كل إعادة بناء (اللاحقة والقسم لكل حزمة)، و`target_norm.sh` جديد يوحّد الشكل: الأربع الإجبارية أولاً بـ`!`، سطر لكل حزمة، أقسام الكيبوكسات في النهاية بلا أقسام فارغة — ويُستدعى من المثبّت والخدمة وWebUI.
- **رقعة أمنية لكل قسم (v2.5)**: `/data/adb/store_falcon/patch.conf` اختياري (`system=` / `vendor=` / `boot=` بصيغة YYYY-MM-DD) يتجاوز تاريخ بصمة الأصبع لكل قسم على حدة في `security_patch.txt` والخصائص — أي سطر غائب أو غير صالح يأخذ تاريخ البصمة.
- **إعادة فرض أعلام STRONG دورياً (v2.5)**: حلقة مراقب المحرك (كل 120 ث) تعيد تطبيق الأعلام (`spoofProvider=0`، `spoofVendingFinger=1` على SDK 33+، …) عبر `pif_deploy.sh ensure` كل 30 دورة (~ساعة) بلا قتل GMS — ضد أي محرّر/محدّث يقلبها إلى إعدادات ضعيفة.
- **تعطيل مزيفات الروم (v2.5)**: `rom_spoof_block.sh` جديد (يُستدعى من `post-fs-data.sh`) يعطّل PixelPropsUtils / PropImitationHooks / EntryHooks عند اكتشافها فقط، مع إلغاء خيار عبر `/data/adb/falcon/rom_spoof_block_off`.
- **استطلاع أخفّ (v2.5)**: حلقة الإخفاء التلقائي (كل 10 ث) تفحص قائمة الحزم فقط إذا تغيّر `/data/system/packages.list` (mtime:size) — بلا عمل على جهاز ساكن، مع رجوع للسلوك القديم إن غاب `stat`.
- **تذكّر أفضل مُنزِّل (v2.5)**: `kb_sync.sh` يخزّن آخر أداة تنزيل نجحت (`/data/adb/falcon_keysync/.dl_engine`) ويجرّبها أولاً (curl / busybox wget / wget).
- **تشخيصات إضافية (v2.5)**: `logcollect.sh` يضيف أعمار عمليات keystore2 والمحرك، خصائص `init.svc.keystore2`/`ro.hardware.keystore`، سلامة الكيبوكس (قلب الملف/عدد الشهادات/المفاتيح)، شكل target (عدد `!` و`?` والأقسام)، الرقعة، وسوم السجل، وسطور `avc: denied` المتعلقة بـ keystore.
- **متانة Action (v2.5)**: `action.sh` يعيد تنفيذ نفسه تحت busybox ash عند تشغيله من mksh/toybox sh (Magisk Alpha الجديد) مع فحص `set +o standalone` الآمن.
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
├── zygisk_host.sh      فحص مضيف Zygisk + KernelSU UAPI (v2.2)
├── card.sh             كاتب بطاقة الوحدة الحيّة — رئيسية + FALCON TRICKY (v2.3)
├── target_build.sh     بناء قائمة الحماية target.txt — جوجل بلاحقة ! + OEM + أوضاع/كيبوكسات لكل تطبيق (v2.5)
├── target_norm.sh      توحيد target.txt — الإجباري أولاً بـ! + أقسام [kb.xml] (v2.5)
├── rom_spoof_block.sh  تعطيل مزيفات الروم (PixelProps/pihooks) عند اكتشافها (v2.5)
├── denylist.sh         إضافة حزم جوجل إلى Magisk DenyList بلا لمس Enforcement (v2.4)
├── boot_props.sh       خصائص متأخرة + مزامنة الرقعة الأمنية مع المحرك (v2.4)
├── kb_mirror.sh        مرآة الكيبوكس لكل مسارات المحرك بصلاحيات 755/644 (v2.4)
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
  - على KernelSU Next المستقر (UAPI 5): استخدم **Zygisk Next 1.5.3** — نسخة 1.5.4+ تشترط UAPI 7 ويرفض مثبّتها الجهاز (v2.2). المثبّت في v2.3 ينزّل 1.5.3 تلقائياً إلى `/sdcard/Download` إن لم يكن هناك مضيف Zygisk.
- ARM 32/64 (يدعم x86 أيضاً للمحرك)

## تنبيه الكيبوكس

الكيبوكس المرفق صالح حتى **2027-01-08** ويجب تجديده قبل ذلك — يمكنك استيراد كيبوكس جديد
من واجهة FALCON TRICKY في أي وقت.
