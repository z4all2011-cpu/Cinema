# سينما بارتي | Cinema Party App (Android & Future iOS)

تطبيق Flutter للمشاهدة المتزامنة بين شخصين في مكانين مختلفين باستخدام **إضافات Stremio** (أفلام، مسلسلات، ترجمة، وبث تورنت مدمج بدون Debrid على Android).

## البنية المعمارية (جاهزة لـ Android و iOS)
- `lib/models/stremio_models.dart` — نماذج بروتوكول Stremio (`manifest`, `catalog`, `meta`, `stream`, `subtitles`).
- `lib/services/stremio_service.dart` — عميل إضافات Stremio (مُدمج معه **Cinemeta** و**OpenSubtitles v3**، مع إمكانية إضافة أي Addon عبر `manifest.json` أو `stremio://`).
- `lib/services/watch_party_sync_service.dart` — مزامنة الغرف والدردشة عبر الإنترنت (`MQTT over TLS`) مع تشفير ومصادقة الرسائل بمفتاح الغرفة (SHA-256 CTR + HMAC-SHA256).
- `lib/services/stream_resolver_service.dart` — طبقة تجريدية تفصل تحويل المصادر:
  - الروابط المباشرة (`HTTPS`/`HTTP`) تعمل على **Android و iOS**.
  - روابط التورنت (`infoHash` / `magnet`) تُحوَّل على **Android** عبر `TorrentBridge.kt` (`TorrentStream-Android:3.0.0` + خادم HTTP Range محلي).
  - لـ **iOS مستقبلاً**: فقط اربط محرك تورنت iOS (مثل `Libtorrent` عبر `MethodChannel` على `com.cinemaparty/torrent`) أو استخدم إضافات Debrid دون تغيير كود الواجهة أو المزامنة.
- `lib/main.dart` و `lib/screens/media_detail_sheet.dart` — مشغل `media_kit` (`libmpv` الداعم لـ MKV/MP4/SRT/ASS)، شاشة المكتبة، مدير الإضافات، والدردشة.

## طريقة الاستخدام على الهاتفين
1. يفتح الطرف الأول التطبيق ويضغط **الغرفة > إنشاء غرفة جديدة** (سيُنسخ الكود المكون من 6 أحرف تلقائياً).
2. يفتح الطرف الثاني التطبيق ويضغط **الغرفة** ثم يدخل الكود ويضغط **انضمام**.
3. من تبويب **إضافات Stremio** أضف رابط `manifest.json` لأي إضافة مصادر (مثل Torrentio) مرة واحدة.
4. من تبويب **المكتبة** اختر الفيلم أو الحلقة والمصدر — سيبدأ البث على الهاتفين مع مزامنة التشغيل والإيقاف والتقديم والترجمة والدردشة.

## التصدير لـ iOS مستقبلاً (على macOS)
```bash
flutter pub get
cd ios && pod install && cd ..
flutter build ios
```
