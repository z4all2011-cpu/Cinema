# تقرير المراجعة النقدية الشاملة — Cinema Party (`v1.0.10+10`)

> **طبيعة التقرير:** مراجعة هندسية وأمنية وتجربة مستخدم (UX) صريحة ومباشرة بنظام القراءة فقط (Read-Only) على الكود الفعلي للنسخة `v1.0.10+10` وملف `app-arm64-v8a-release.apk` المبني فعلياً. كل ملاحظة أدناه مستندة إلى المسار ورقم السطر الحقيقيين في المشروع.

---

## بطاقة التقييم الصريح (من 10)

| البعد | التقييم | الخلاصة الصريحة |
| :--- | :---: | :--- |
| **1. المعمارية وقابلية الصيانة** | **4.5 / 10** | ملف `lib/main.dart` تضخّم إلى **1,768 سطراً** (God File)، مع 3 أنماط إدارة حالة مختلفة وأحداث MQTT غير مُنمّطة (`Map<String, dynamic>`). |
| **2. الأمن والخصوصية** | **5.0 / 10** | تحسّن ملحوظ بعد AES-GCM ورمز التورنت المحلي، لكن **الإصدار المنشور ما زال موقّعاً بمفتاح `debug`**، والوسيط العام `broker.emqx.io` بلا حماية من Replay Attack وبه ثغرة انتحال `hostSenderId`. |
| **3. الاعتمادية وحالات الطرف** | **5.0 / 10** | انقطاع الشبكة أو وضع التطبيق بالخلفية يكسر المزامنة دون إعادة طلب الحالة؛ القفز الخطي `stream.skip()` يجمّد ملفات MP4 الكبيرة؛ ولا يوجد تنظيف للكاش التورنت عند الإقلاع بعد الكراش. |
| **4. تجربة المستخدم والمنتج (UX)** | **6.0 / 10** | ميزة «استراحة + دفترنا» وإشعارات التحديث ممتازة كفكرة، لكن **رابط دعوة واتساب (`github.io/Cinema`) غير منشور فعلياً على `origin/main`**، وتتسرب استثناءات Dart التقنية للمستخدم، وتغيب إشعارات الألعاب وملخص الجولة. |
| **5. الأداء والبطارية وحجم التطبيق** | **5.5 / 10** | حجم APK (`43.8 MB`) سببه الحقيقي تخزين 4 مكتبات `.so` بدون ضغط (`41.96 MB` = 96.1%). تشفير الفيديو البرمجي `hwdec: 'no'` و`setState()` الشامل على كل نبضة تورنت يستنزفان البطارية. |
| **6. الاختبارات وخط النشر (CI/CD)** | **4.0 / 10** | **خطر فقدان كامل الكود المصدري**: الفرع المحلي `master` لم يُرفع لأي مستودع بعيد؛ 0 اختبارات Widget، 0 اختبارات للتشفير أو الترجمة أو Kotlin. |
| **التقييم الإجمالي للمشروع** | **5.0 / 10** | **نموذج وظيفي قوي وممتع للاستخدام الشخصي، لكنه غير جاهز للإطلاق العام قبل حل 4 مخاطر P0 حقيقية.** |

---

## 1. المعمارية وقابلية الصيانة (Architecture & Code Debt)

### 1.1 `lib/main.dart` تحوّل رسمياً إلى God File (1,768 سطراً)
- **الموقع:** `lib/main.dart:58-1768`
- **المشكلة:** صنف `_HomeWatchPartyScreenState` واحد يدير:
  1. تهيئة المشغل `media_kit` وخصائص `mpv` وتبديل فك التشفير (`65-225`)
  2. جلب وعرض وبحث كتالوجات Stremio (`227-309`, `1420-1695`)
  3. المزامنة عبر MQTT وحساب الانجراف (`155-182`, `396-480`)
  4. اختيار وتحويل وإزاحة ملفات الترجمة SRT/VTT (`482-615`)
  5. نوافذ الغرفة (`635-698`) والروابط العميقة Deep Links (`700-793`)
  6. إشعارات وحوارات التحديث التلقائي (`800-941`)
  7. بناء الواجهة بالكامل بما فيها 3 تبويبات (`980-1768`)
- **النطاق الحرج لإعادة البناء:** يوجد **23 استدعاء `setState()`** داخل `main.dart`؛ كل واحد منها يعيد بناء `Scaffold` بالكامل مع ويدجت `Video` و`IndexedStack` (التبويبات الأربعة معاً).
- **ما يجب استخراجه فوراً:**
  1. `SubtitleService` (تحويل SRT→VTT، الإزاحة الزمنية، تنظيف الملفات المؤقتة).
  2. `DeepLinkService` (تحليل الروابط العميقة وإدارة `_pendingRoomId`).
  3. `PlaybackSyncCoordinator` (فصل منطق `media_kit` + `_remoteLockTimer` + `drift_check` عن الواجهة).
  4. نقل التبويبات (`LibraryTab`, `AddonsTab`, `ChatTab`) وحوارات `RoomDialog` و`UpdateDialog` إلى ملفات مستقلة أسوة بـ `BreakGameTab`.

### 1.2 تشتت إدارة الحالة وضعف التنميط (`Map<String, dynamic>`)
- **الموقع:** `lib/services/watch_party_sync_service.dart:38`, `lib/main.dart:396`, `lib/services/break_game_controller.dart:288`
- **المشكلة:**
  - المشروع يستخدم **3 أنماط إدارة حالة متضاربة**: `ValueNotifier` في `WatchPartySyncService`، `ChangeNotifier` في `BreakGameController`، وحقول خام + `setState` في `main.dart` و`StremioService`.
  - بروتوكول الأحداث يعتمد كلياً على `Map<String, dynamic>` بمفاتيح نصية حرة (`'type'`, `'posMs'`, `'action'`, `'game_state'`) دون `sealed class` أو DTOs؛ أي خطأ إملائي بسيط يُسقط الحدث بصمت.
- **ملاحظة على `lib/widgets/break_game_tab.dart` (1,125 سطراً):** عزله عن `main.dart` قرار ممتاز، لكنه بدأ يتضخم بدوره ويجب تقسيمه لاحقاً إلى 4 ملفات فرعية لكل وضع لعب + عرض `دفترنا`.

### 1.3 تكرار الكود وبقايا غير مستخدمة
- **تكرار تطبيع روابط Google Drive:** موجود مرتين بتعبيرات نمطية مختلفة في `lib/services/app_update_service.dart:200-208` (يدعم `file/d/` فقط) و`lib/services/stream_resolver_service.dart:80-90` (يدعم `file/d/` و`open?id=` و`uc?id=`).
- **اعتماد غير مستخدم:** `cupertino_icons: ^1.0.8` في `pubspec.yaml:36` لا يُستخدم في أي ملف، لكنه يُضيف `CupertinoIcons.ttf` (`250 KB` خام) داخل APK.
- **بقايا قالب:** تعليقات `TODO` في `android/app/build.gradle.kts:34,40`، وملف `update.json` قديم في الجذر، ومجلد `ios/` غير مدعوم فعلياً في الجسور الأصلية.

---

## 2. تدقيق الأمن والخصوصية (Post-P0/P1 Reality Check)

### 2.1 [P0] التطبيق المنشور حتى `v1.0.10` ما زال موقّعاً بمفتاح `debug`!
- **الموقع:** `android/app/build.gradle.kts:16-18,65-72` (غياب `android/key.properties` فعلياً على القرص).
- **المشكلة:** الكود يسقط تلقائياً إلى `signingConfigs.getByName("debug")` مع تحذير فقط. أي APK منشور بمفتاح debug العام معرض للانتحال، ولا يمكن رفعه لـ Google Play، وعندما تنتقل مستقبلاً لمفتاح Release حقيقي سيُضطر كل المستخدمين لحذف التطبيق وإعادة تثبيته (مع فقدان محفوظات **دفترنا** وإضافات Stremio).

### 2.2 [P0] ثغرات حقيقية باقية في `WatchPartySyncService` رغم الترقية إلى AES-GCM
- **الموقع:** `lib/services/watch_party_sync_service.dart:28-29,53-73,170-210`
- **المشاكل الفعلية:**
  1. **اشتقاق المفتاح والموضوع من كود من 6 أحرف على وسيط عام (`broker.emqx.io:8883`):**
     - الكود مكون من 6 أحرف من أبجدية 32 حرفاً (`32^6 ≈ 1.07 مليار` احتمال فقط) ومشتق بـ `SHA-256` واحد سريع (`line 71`) بدون Salt أو PBKDF2/Argon2. أي مهاجم يشترك في `cinemaparty/v1/#` على `broker.emqx.io` يرى جميع الغرف النشطة ويمكنه كسر مفتاح أي غرفة على GPU خلال ثوانٍ.
  2. **غياب الحماية من Replay Attacks:** رغم أن AES-GCM يصادق الحزمة بـ `aad: _topic` (`line 83`)، لا يوجد `seq` تصاعدي أو تحقق من `timestamp`. يمكن التقاط حزمة مشفرة (`pause` أو `load_stream` أو `game_action`) وإعادة بثها مراراً لتخريب الجلسة.
  3. **تجاوز قفل المضيف (`host_lock`) بانتحال `hostSenderId` (`line 174-187`):**
     ```dart
     if (!isHost && data['isHost'] == true && senderId != null) {
       hostSenderId = senderId;
     }
     ```
     أي طرف يرسل `{'type': 'hello', 'isHost': true}` يستطيع **استبدال `hostSenderId` في أي لحظة** ثم إرسال `host_lock: false` أو فرض `load_stream`! يجب تثبيت `hostSenderId` مرة واحدة فقط (أو توقيع رسائل المضيف بمفتاح منفصل في رابط الدعوة).

### 2.3 [P1] نقاط ضعف متبقية في `TorrentBridge.kt`
- **الموقع:** `android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt:338-405`
- **المشاكل:**
  1. **اختناق تجمع الخيوط (Thread Pool Starvation):** `LocalTorrentHttpServer` يستخدم `Executors.newFixedThreadPool(8)` (`line 338`) **نفسه** لحلقة `serverSocket.accept()` (خيط دائم) + اتصالات العملاء (7 خيوط متبقية)، بدون ضبط `socket.soTimeout`! إذا تعلّقت 7 مقابس (أو نفّذ `mpv` عدة طلبات Range بطيئة) يتجمد الخادم بالكامل.
  2. **قراءة ترويسات HTTP غير محدودة (`line 390-396`):** حلقة `while (true) { reader.readLine() }` لا تضع حداً لعدد الأسطر أو طول السطر.
  3. **سياسة الشبكة (`android/app/src/main/res/xml/network_security_config.xml:18`):** ما زالت `<base-config cleartextTrafficPermitted="true">` مفتوحة للإنترنت بالكامل (مع قفل GitHub/Google/Stremio فقط على HTTPS). بما أن `libmpv` يفتح مقابس C++ مباشرة ولا يتأثر بسياسة Android Java، يمكن قفل `base-config` إلى `false` والسماح بـ `127.0.0.1` فقط (مع استثناء إضافات Stremio HTTP إن لزم).

### 2.4 [P1] ثغرات المحدّث `AppUpdateService` و`AppUpdateBridge.kt`
- **الموقع:** `lib/services/app_update_service.dart:251-258`, `android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/AppUpdateBridge.kt:39-75`
- **المشاكل:**
  1. **تجاوز صامت لـ SHA-256 عند غيابه:** إذا لم يحتوِ وصف الإصدار على سطر `SHA-256:` (كما في `v1.0.8`) أو لصق المستخدم رابطاً يدوياً، يُكمِل التثبيت بدون أي تحذير أو تحقق.
  2. **غياب التحقق من شهادة التوقيع قبل فتح المثبّت (`AppUpdateBridge.kt:59-71`):** لا يتحقق الجسر من تطابق شهادة APK المحمّل مع شهادة التطبيق المثبّت، ولا يتحقق من `versionCode > installedVersionCode` قبل تنزيل ~44 MB!

### 2.5 تدقيق الحافظة (Clipboard) — نتيجة إيجابية
- **الموقع:** `lib/main.dart:652`
- **النتيجة:** التطبيق يستخدم `Clipboard.setData` فقط عند إنشاء الغرفة، ولا يوجد أي `Clipboard.getData` تلقائي في كامل الكود. بالتالي **لا يوجد أي تسريب خصوصية أو إشعار مزعج في Android 12+** من قراءة الحافظة.

---

## 3. الاعتمادية وحالات الطرف (Real-World Reliability)

### 3.1 [P0] انقطاع الشبكة (Wi-Fi ↔ 4G) والعمل بالخلفية يكسران المزامنة بصمت
- **الموقع:** `lib/services/watch_party_sync_service.dart:129-145`, `lib/main.dart:155-182`
- **المشكلة:**
  - تم تفعيل `autoReconnect = true` و`resubscribeOnAutoReconnect = true`، لكن **لم يُربط `client.onAutoReconnected`** لإعادة إرسال `hello` و`request_state`. إذا انقطع اتصال الضيف 30 ثانية وتغيّرت الحلقة أو بطاقة اللعبة، يعود متصلاً لكنه يبقى عالقاً على الحالة القديمة.
  - لا يوجد `WidgetsBindingObserver` لمراقبة `AppLifecycleState.resumed`؛ عند عودة التطبيق من الخلفية أو فتح قفل الشاشة لا يتم فحص صحة الاتصال أو استعادة المزامنة.

### 3.2 [P1] حلقة تصادم المزامنة (`Sync Fight`) عند البطء أو التخزين المؤقت
- **الموقع:** `lib/main.dart:155-182,309-315,446-477`
- **المشكلة:**
  - مدة `_remoteLockTimer` ثابتة على `900ms` (`line 312`). عند استلام `sync` وتشغيل `await _player.seek(...)` على بث تورنت محلي، غالباً يستغرق الـ seek أكثر من 900ms، فينتهي القفل ويُعيد الضيف بث حدث `sync` معاكس للمضيف!
  - `drift_check` (`line 446-455`) يُجبر الضيف على الـ `seek` كل 5 ثوانٍ إذا زاد الفرق عن `2300ms` **حتى لو كان الضيف في حالة `buffering` أو موقّفاً مؤقتاً**، ولا يعوّض زمن الرحلة (`latencyMs / 2`).

### 3.3 [P1] تجمّد `LocalTorrentHttpServer` عند الـ Seek وتسريب مساحة الكاش بعد الكراش
- **الموقع:** `android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt:83-93,133,424-430`
- **المشاكل:**
  1. **تخطّي خطي (`stream.skip(toSkip)`):** عند تشغيل ملفات MP4 (التي يكون فهرس `moov` في نهايتها) أو تقديم الفيديو للأمام، يطلب `mpv` نطاقاً قرب نهاية الملف؛ `TorrentStream.videoStream.skip()` يتخطى البايتات خطياً أو ينتظر تنزيل القطع المتسلسلة، مما يسبب التوقف لعدة دقائق.
  2. **تسريب تخزين الكاش (`cacheDir/torrents/`):** `cleanupOldSessionDirs` لا تُستدعى أبداً عند تشغيل التطبيق؛ إذا قُتل التطبيق من النظام أو حدث كراش أثناء البث، تبقى مئات الميجابايت من مقاطع التورنت في الكاش حتى يشغّل المستخدم تورنتاً جديداً.
  3. **ملف الترجمة المؤقت `_lastSubFile` (`main.dart:98,943-977`):** لا يُحذف عند `dispose()`.
  4. **غياب `try/catch` في اختيار ملف ترجمة محلي (`main.dart:504-518`)** وصمت تام إذا فشل تحميل ترجمة الإضافة برمز غير `200` (`line 551`).
  5. **غياب Foreground Service:** في Android 12–15، انتقال المستخدم لواتساب لدقيقة أثناء تحميل التورنت يسمح للنظام بتجميد مقابس الشبكة وإيقاف التحميل.

### 3.4 [P1] ثغرات `StremioService` عند الإضافات البطيئة أو المعطّلة
- **الموقع:** `lib/services/stremio_service.dart:24,71-102,152,163-180`
- **المشاكل:**
  1. `_fallbackBuiltinAddon` لا يتضمن fallback لإضافة `opensubtitles-v3.strem.io`؛ لو تعذّر الاتصال بها لحظة الإقلاع، تختفي ترجمات الإضافات طوال الجلسة!
  2. `fetchMeta` (`line 165`) يطلب الإضافات **بشكل تسلسلي** بمهلة 20 ثانية لكل إضافة؛ إضافة واحدة ميتة تعطّل فتح تفاصيل الفيلم 20 ثانية كاملة.
  3. `fetchCatalog` (`line 152`) يُرجع `[]` عند أي رمز HTTP غير 200 دون رمي خطأ، فيظهر للمستخدم "لا توجد عناصر" بدل رسالة خطأ واضحة.
  4. `_catalogCache` (`line 24`) لا يحتوي على حد أقصى للحجم أو تنظيف للمدخلات المنتهية.

---

## 4. تجربة المستخدم والمنتج (UX & Product Friction)

### 4.1 [P0] رابط الدعوة المشترك في واتساب مكسور عملياً الآن!
- **الموقع:** `lib/main.dart:786-793`, `docs/index.html`, `docs/.well-known/assetlinks.json`
- **المشكلة الصريحة:** التطبيق يشارك حالياً الرابط:
  `https://z4all2011-cpu.github.io/Cinema/?room=<CODE>`
  لكن فرع `origin/main` على GitHub ما زال يحتوي فقط على 4 ملفات قديمة (`README.md`, `index.html`, `local-proxy.mjs`, `worker.js`) — أي أن **`docs/index.html` و`docs/.well-known/assetlinks.json` لم يُرفعا أصلاً إلى GitHub**! بالتالي أي صديق يضغط الرابط في واتساب لن يصل لصفحة التحويل للتطبيق ولن يعمل App Link التحقق التلقائي!

### 4.2 [P1] تسريب الأخطاء التقنية الخام للمستخدم العربي
- **الموقع:** `lib/main.dart:168,282,560,660,690,780,1609`
- **المشكلة:** عبارات مثل `'فشل الاتصال بالغرفة: $e'` و`'خطأ في المشغل: $err'` تعرض رسائل إنجليزية تقنية طويلة مثل `SocketException: OS Error: No address associated with hostname` بدلاً من رسائل عربية واضحة مع زر «إعادة المحاولة».

### 4.3 نقد صريح لميزة «استراحة + دفترنا» (`BreakGameTab` & `BreakGameController`)
- **الموقع:** `lib/widgets/break_game_tab.dart`, `lib/services/break_game_controller.dart`, `lib/data/break_game_questions.dart`
- **نقاط الاحتكاك الحقيقية:**
  1. **غياب إشعار بدء اللعبة للشريك (`main.dart:1416`, `break_game_controller.dart:307`):** إذا بدأ المضيف لعبة في تبويب «استراحة» وكان الضيف على تبويب «المكتبة» أو «الدردشة»، لا تظهر أي شارة (Badge) على أيقونة «استراحة» ولا Toast يخبره أن شريكه ينتظره!
  2. **لا يوجد ملخص نهاية الجولة أو نقاط التوافق (`break_game_controller.dart:161`):** عند الوصول لآخر سؤال والضغط على «التالي»، يلتف العداد بصمت من البطاقة 12 إلى البطاقة 1 دون شاشة ختامية مثل «انتهت الجولة • نسبة التطابق 75%».
  3. **تكرار الحفظ في «دفترنا» (`break_game_controller.dart:492`):** لأن معرّف الحفظ يتضمن `millisecondsSinceEpoch`، الضغط مرتين على «حفظ في دفترنا» لنفس البطاقة يحفظ نسختين مكررتين دون منع أو مؤشر «تم الحفظ ✓».
  4. **محدودية بنك الأسئلة والدفتر:** 28 بطاقة نقاش + 12 موقفاً + 12 «من فينا؟» تُستهلك خلال سهرتين فقط، ولا يوجد تتبع للبطاقات المقروءة مسبقاً، ولا بحث/فلترة داخل «دفترنا»، ولا إمكانية إضافة سؤال مخصص أو مشاركة بطاقة محفوظة.
  5. **انتقال مفاجئ عند الانضمام المتأخر:** إذا بدأ المستخدم فردياً ثم انضم لغرفة، لا يبث حالته تلقائياً إلا عند حدث `peer_joined` للمضيف فقط.

---

## 5. الأداء، البطارية، وحجم التطبيق (تفكيك فعلي لملف APK)

### 5.1 لماذا حجم `app-arm64-v8a-release.apk` هو `43.8 MB`؟ (قياس فعلي)
بتفكيك ملف `app-arm64-v8a-release.apk` (`43.67 MB` مضغوط / `45.22 MB` خام، 374 ملفاً):
- `lib/arm64-v8a/libtorrent4j.so` — **11.93 MB** (غير مضغوط داخل الـ ZIP)
- `lib/arm64-v8a/libmpv.so` — **11.80 MB** (غير مضغوط داخل الـ ZIP)
- `lib/arm64-v8a/libflutter.so` — **11.04 MB** (غير مضغوط داخل الـ ZIP)
- `lib/arm64-v8a/libapp.so` — **7.19 MB** (غير مضغوط داخل الـ ZIP)
- `classes.dex` — **0.63 MB** مضغوط (`1.64 MB` خام)
- `libmediakitandroidhelper.so` (`0.37 MB`) + `libdartjni.so` (`0.13 MB`)
- **ملفات غير ضرورية مدمجة:**
  - `CupertinoIcons.ttf` (`0.11 MB` مضغوط / `0.25 MB` خام) — غير مستخدم نهائياً.
  - `packages/media_kit/assets/web/hls1.4.10.js` (`0.11 MB` مضغوط / `0.36 MB` خام) — ملف ويب في APK أندرويد.

> **الاستنتاج الصريح:** **96.1%** من حجم الـ APK (`41.96 MB`) ناتج عن تخزين مكتبات `.so` بدون ضغط افتراضياً في AGP الحديث. إضافة `packaging { jniLibs { useLegacyPackaging = true } }` في `android/app/build.gradle.kts` ستخفض حجم التنزيل من **`43.8 MB` إلى نحو `18–20 MB`** فوراً (مع أثر بسيط بزيادة المساحة المستهلكة بعد التثبيت).

### 5.2 مستنزفات الأداء والبطارية
1. **إعادة بناء الشاشة كاملة كل ثانية أثناء التورنت (`lib/main.dart:139-145`):** استبدل `_torrentProgress` و`_networkSpeedText` بـ `ValueNotifier` + `ValueListenableBuilder` لتحديث شريط السرعة والتحميل فقط.
2. **فرض فك التشفير البرمجي `hwdec: 'no'` (`lib/main.dart:70,192`):** يستهلك بطارية ومعالجاً مضاعفاً على كل الهواتف ولا يحفظ اختيار المستخدم في `SharedPreferences`.
3. **نبضات MQTT كل 5 ثوانٍ دائماً (`watch_party_sync_service.dart:257`):** لا تتوقف عند التبديل للخلفية.

---

## 6. فجوات الاختبارات وخط النشر (Testing & Release Pipeline)

### 6.1 [P0] خطر فقدان كامل الكود المصدري للتطبيق
- **الواقع الفعلي (`git branch -a`):** فرع `master` المحلي (`ff6d996`) غير مرفوع إلى أي مستودع بعيد؛ و`origin/main` لا يحتوي على كود Flutter أصلاً. أي عطل في القرص الصلب للابتوب يعني **فقدان كامل المشروع**!
- **الحل الفوري:** دفع فرع `master` إلى فرع مستقل على GitHub (مثل `git push -u origin master:flutter-app`) أو إلى مستودع خاص احتياطي فوراً، مع الحفاظ على `origin/main` أو تحديثه لخدمة GitHub Pages.

### 6.2 فجوات التغطية الاختبارية
- يوجد حالياً **21 اختبار وحدة فقط** (Dart خالص) و**صفر** اختبارات لكل من:
  - اختبارات التشفير وفك التشفير (`WatchPartySyncService` AES-GCM و`isSenderAuthorized`).
  - اختبارات تحليل الروابط العميقة (`_parseRoomIdFromUri` — دالة خاصة داخل `State`!).
  - اختبارات تحويل وإزاحة الترجمة (`_toShiftedVtt` / `_shiftTs` — دوال خاصة داخل `State`!).
  - اختبارات الواجهة (Widget Tests) لـ `BreakGameTab` و`MediaDetailSheet` ونافذة التحديث.
  - اختبارات Kotlin لـ `TorrentBridge.kt` (`parseRange`، رفض `403`، إلغاء الجلسات).
- غياب **GitHub Actions CI** يجعل البناء بطيئاً محلياً (3–14 دقيقة) ومعرضاً لأخطاء البيئة (مثل تعطل `gen_snapshot` على `android-arm`).

---

## 7. خطة التنفيذ ذات الأولوية (P0 / P1 / P2)

### P0 — يجب إصلاحها فوراً (فقدان كود، أمان، روابط مكسورة)
1. **نسخ احتياطي ورفع الكود المصدري على GitHub** (مثلاً فرع `flutter-app` أو مستودع مخصص) لمنع فقدان الكود بالكامل.
2. **نشر صفحة التحويل `docs/index.html` على GitHub Pages** (`z4all2011-cpu/Cinema`) حتى يعمل رابط الدعوة المشارَك على واتساب فعلياً.
3. **إنشاء مفتاح Release حقيقي (`android/key.properties` + `.jks`)** وتحديث `docs/.well-known/assetlinks.json` ببصمته الحقيقية (`android/app/build.gradle.kts:65-72`).
4. **سد ثغرة انتحال `hostSenderId` + إضافة حماية Replay (`seq` + `ts`)** في `lib/services/watch_party_sync_service.dart:170-210`.

### P1 — أثر عالٍ جداً (اعتمادية، سلاسة المزامنة، تنظيف المعمارية)
5. **إصلاح استعادة المزامنة بعد تبديل الشبكة والخلفية:** ربط `onAutoReconnected` في `watch_party_sync_service.dart:132` + إضافة `WidgetsBindingObserver` في `main.dart` + تحسين `_remoteLockTimer` وإيقاف `drift_check` أثناء `_isBuffering` (`main.dart:446-455`).
6. **تأمين `LocalTorrentHttpServer` وتنظيف كاش التورنت عند الإقلاع:** إضافة `socket.soTimeout`، فصل خيط `accept()` عن تجمع العمال (`TorrentBridge.kt:338-405`)، وتنظيف `cacheDir/torrents/` عند بدء التطبيق وحذف `_lastSubFile` في `dispose()`.
7. **تفكيك `lib/main.dart` وإزالة عاصفة `setState()`:** تحويل `_torrentProgress`/`_networkSpeedText` إلى `ValueNotifier`، واستخراج `SubtitleService` و`DeepLinkService` وتوحيد `GoogleDriveUrlHelper` وتغليف استثناءات المستخدم برسائل عربية واضحة.
8. **تقوية `AppUpdateService` و`StremioService`:** فحص `versionCode` وشهادة APK في `AppUpdateBridge.kt`، إضافة fallback لـ `opensubtitles-v3` في `stremio_service.dart:71-102`، وتحويل `fetchMeta` للبحث المتوازي.

### P2 — صقل وتوسعة (تجربة «استراحة v2»، حجم التطبيق، CI)
9. **ترقية «استراحة + دفترنا» v2:** شارة إشعار على تبويب «استراحة» عند بدء الشريك للعبة، شاشة ملخص ونسبة توافق بنهاية الجولة، منع التكرار + بحث وفلترة داخل «دفترنا»، وإضافة أسئلة مخصصة.
10. **تقليل حجم تنزيل APK للنصف + تنظيف الأصول:** تفعيل `useLegacyPackaging = true` (خفض الحجم إلى ~19 MB)، إزالة `cupertino_icons` من `pubspec.yaml:36`، وحفظ تفضيل `hwdec` في `SharedPreferences`.
11. **إضافة اختبارات التشفير والترجمة والـ Deep Links + GitHub Actions CI** لبناء وإصدار الـ APK تلقائياً.

---

## أفضل 5 تحسينات بأعلى عائد (Top 5 ROI) لإصدار `v1.0.11`

1. **رفع كود Flutter إلى GitHub + تفعيل GitHub Pages لـ `docs/index.html`** — يحمي مشروعك من الضياع ويُصلح فوراً رابط الدعوة في واتساب.
2. **استبدال `setState()` في `progressStream` بـ `ValueNotifier` + إصلاح `onAutoReconnected` و`drift_check` أثناء الـ buffering** — يرفع سلاسة التشغيل والمزامنة الحقيقية بين هاتفين بشكل دراماتيكي.
3. **إنشاء مفتاح Release keystore حقيقي قبل اتساع قاعدة المستخدمين** — يمنع مشكلة حذف التطبيق لاحقاً ويُفعّل Android App Links الحقيقية.
4. **ترقية «استراحة + دفترنا» بشارة تنبيه للشريك + شاشة نتيجة التوافق + منع الحفظ المكرر** — يحوّل الميزة الجديدة من MVP إلى تجربة مصقولة وممتعة فعلاً.
5. **تفعيل `useLegacyPackaging = true` وإزالة `cupertino_icons` وتنظيف كاش التورنت عند الإقلاع** — يقلّص حجم تنزيل الـ APK للنصف تقريباً (~19 MB بدل 43.8 MB) ويمنع امتلاء ذاكرة الهاتف.
