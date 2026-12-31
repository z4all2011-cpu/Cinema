/// بناء وتحليل روابط دعوة الغرف (HTTPS القابل للنقر عبر GitHub Pages + المخطط المخصص).
class InviteLinkService {
  static const String inviteHost = 'z4all2011-cpu.github.io';
  static const String inviteBaseUrl = 'https://z4all2011-cpu.github.io/Cinema/join/';
  static final RegExp _roomCodePattern = RegExp(r'^[A-Z0-9]{4,12}$');

  static String buildInviteUrl(String roomCode) {
    final clean = roomCode.trim().toUpperCase();
    return '$inviteBaseUrl?room=${Uri.encodeQueryComponent(clean)}';
  }

  static String buildShareMessage(String roomCode) {
    final clean = roomCode.trim().toUpperCase();
    final url = buildInviteUrl(clean);
    return 'انضم إليّ في سينما بارتي!\nاضغط على الرابط للانضمام:\n$url\n\nأو أدخل كود الغرفة: $clean';
  }

  /// يستخرج كود الغرفة الصالح (4–12 حرفاً/رقماً) من روابط:
  /// - `cinemaparty://join?room=XXXXXX`
  /// - `https://z4all2011-cpu.github.io/Cinema/join/?room=XXXXXX` (مع أو بدون شرطة مائلة أخيرة)
  static String? parseRoomIdFromUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final lowerPath = uri.path.toLowerCase();

    final isCustomScheme = scheme == 'cinemaparty' && host == 'join';
    final isHttpsJoin = scheme == 'https' &&
        host == inviteHost &&
        (lowerPath == '/cinema/join' ||
            lowerPath == '/cinema/join/' ||
            lowerPath.startsWith('/cinema/join/') ||
            lowerPath == '/cinema' ||
            lowerPath == '/cinema/');

    if (!isCustomScheme && !isHttpsJoin) return null;

    const acceptedKeys = {'room', 'roomid', 'code'};
    for (final entry in uri.queryParameters.entries) {
      if (!acceptedKeys.contains(entry.key.toLowerCase())) continue;
      final normalized = entry.value.trim().toUpperCase();
      if (_roomCodePattern.hasMatch(normalized)) {
        return normalized;
      }
      return null;
    }
    return null;
  }
}
