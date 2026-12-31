import 'package:flutter_test/flutter_test.dart';
import 'package:cinema_party_app/services/invite_link_service.dart';

void main() {
  group('InviteLinkService', () {
    test('builds clickable GitHub Pages /join invite URL and Arabic share message', () {
      expect(
        InviteLinkService.buildInviteUrl('dcphwj'),
        'https://z4all2011-cpu.github.io/Cinema/join/?room=DCPHWJ',
      );
      final msg = InviteLinkService.buildShareMessage('ab12cd');
      expect(msg, contains('https://z4all2011-cpu.github.io/Cinema/join/?room=AB12CD'));
      expect(msg, contains('AB12CD'));
    });

    test('parses custom scheme cinemaparty://join?room=XXXXXX (case-insensitive)', () {
      expect(
        InviteLinkService.parseRoomIdFromUri(Uri.parse('cinemaparty://join?room=abc123')),
        'ABC123',
      );
      expect(
        InviteLinkService.parseRoomIdFromUri(Uri.parse('CINEMAPARTY://JOIN?CODE=xy99z1')),
        'XY99Z1',
      );
    });

    test('parses HTTPS /Cinema/join URLs with and without trailing slash', () {
      expect(
        InviteLinkService.parseRoomIdFromUri(
          Uri.parse('https://z4all2011-cpu.github.io/Cinema/join/?room=dcphwj'),
        ),
        'DCPHWJ',
      );
      expect(
        InviteLinkService.parseRoomIdFromUri(
          Uri.parse('https://z4all2011-cpu.github.io/Cinema/join?room=KLM456'),
        ),
        'KLM456',
      );
      expect(
        InviteLinkService.parseRoomIdFromUri(
          Uri.parse('https://Z4ALL2011-CPU.GITHUB.IO/cinema/JOIN/?roomId=qwe789'),
        ),
        'QWE789',
      );
    });

    test('rejects unknown hosts, invalid paths, malformed codes, and short codes', () {
      expect(
        InviteLinkService.parseRoomIdFromUri(
          Uri.parse('https://evil.example.com/Cinema/join/?room=ABC123'),
        ),
        isNull,
      );
      expect(
        InviteLinkService.parseRoomIdFromUri(
          Uri.parse('https://z4all2011-cpu.github.io/other/?room=ABC123'),
        ),
        isNull,
      );
      expect(
        InviteLinkService.parseRoomIdFromUri(
          Uri.parse('cinemaparty://join?room=AB'),
        ),
        isNull,
      );
      expect(
        InviteLinkService.parseRoomIdFromUri(
          Uri.parse('cinemaparty://join?room=ABC-123!'),
        ),
        isNull,
      );
    });
  });
}
