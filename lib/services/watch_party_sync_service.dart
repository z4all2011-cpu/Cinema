import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

enum RoomConnectionState { disconnected, connecting, connected }

class ChatEntry {
  final String sender;
  final String text;
  final bool isMe;
  final DateTime time;

  ChatEntry({
    required this.sender,
    required this.text,
    required this.isMe,
    DateTime? time,
  }) : time = time ?? DateTime.now();
}

/// خدمة المزامنة والدردشة عبر الإنترنت بين هاتفين في مكانين مختلفين
/// باستخدام MQTT over TLS مع تشفير ومصادقة الرسائل بمفتاح الغرفة.
class WatchPartySyncService {
  static const _brokerHost = 'broker.emqx.io';
  static const _brokerPort = 8883;

  final connectionState = ValueNotifier<RoomConnectionState>(RoomConnectionState.disconnected);
  final statusText = ValueNotifier<String>('غير متصل بغرفة');
  final latencyMs = ValueNotifier<int?>(null);
  final peerConnected = ValueNotifier<bool>(false);
  final hostLocked = ValueNotifier<bool>(false);
  final chatMessages = ValueNotifier<List<ChatEntry>>([]);

  final _eventController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get events => _eventController.stream;

  static const int _maxChatEntries = 200;
  static final _aesGcm = AesGcm.with256bits();

  MqttServerClient? _client;
  StreamSubscription? _updatesSub;
  Timer? _heartbeatTimer;

  String? roomCode;
  bool isHost = false;
  String? hostSenderId;
  late final String clientNonce = _randomId(10);

  static String generateRoomCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    return List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  static String _randomId(int len) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random.secure();
    return List.generate(len, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  String get _topic {
    final digest = sha256.convert(utf8.encode('cinemaparty:topic:${roomCode ?? ''}')).toString();
    return 'cinemaparty/v1/${digest.substring(0, 24)}';
  }

  SecretKey _deriveAesKey(String code) {
    final keyBytes = sha256.convert(utf8.encode('cinemaparty:aes256:$code')).bytes;
    return SecretKey(keyBytes);
  }

  Future<String> _encryptEnvelope(Map<String, dynamic> payload) async {
    final code = roomCode!;
    final secretKey = _deriveAesKey(code);
    final plain = utf8.encode(jsonEncode(payload));
    final secretBox = await _aesGcm.encrypt(
      plain,
      secretKey: secretKey,
      aad: utf8.encode(_topic),
    );
    return jsonEncode({
      'n': base64Encode(secretBox.nonce),
      'c': base64Encode(secretBox.cipherText),
      'm': base64Encode(secretBox.mac.bytes),
    });
  }

  Future<Map<String, dynamic>?> _decryptEnvelope(String raw) async {
    final code = roomCode;
    if (code == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final nonce = base64Decode(map['n'] as String);
      final cipher = base64Decode(map['c'] as String);
      final mac = Mac(base64Decode(map['m'] as String));

      final secretKey = _deriveAesKey(code);
      final plain = await _aesGcm.decrypt(
        SecretBox(cipher, nonce: nonce, mac: mac),
        secretKey: secretKey,
        aad: utf8.encode(_topic),
      );
      return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> connect({required String code, required bool asHost}) async {
    await disconnect();
    roomCode = code.trim().toUpperCase();
    isHost = asHost;
    hostSenderId = asHost ? clientNonce : null;
    hostLocked.value = false;
    peerConnected.value = false;
    connectionState.value = RoomConnectionState.connecting;
    statusText.value = 'جاري الاتصال بالغرفة $roomCode...';

    final client = MqttServerClient.withPort(
      _brokerHost,
      'cp_${roomCode}_$clientNonce',
      _brokerPort,
    )
      ..secure = true
      ..keepAlivePeriod = 20
      ..autoReconnect = true
      ..resubscribeOnAutoReconnect = true
      ..logging(on: false);

    client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier('cp_${roomCode}_$clientNonce')
        .startClean();

    client.onConnected = () {
      connectionState.value = RoomConnectionState.connected;
      statusText.value = isHost ? 'غرفة $roomCode (المضيف)' : 'غرفة $roomCode (الضيف)';
    };

    client.onDisconnected = () {
      if (connectionState.value != RoomConnectionState.disconnected) {
        statusText.value = 'جاري إعادة الاتصال...';
      }
    };

    try {
      await client.connect();
      if (client.connectionStatus?.state != MqttConnectionState.connected) {
        throw Exception('فشل الاتصال بخادم المزامنة');
      }
      _client = client;
      client.subscribe(_topic, MqttQos.atLeastOnce);

      _updatesSub = client.updates?.listen((events) async {
        for (final event in events) {
          final msg = event.payload as MqttPublishMessage;
          final raw = MqttPublishPayload.bytesToStringAsString(msg.payload.message);
          final data = await _decryptEnvelope(raw);
          if (data == null || data['senderId'] == clientNonce) continue;
          _handleIncoming(data);
        }
      });

      sendEvent({'type': 'hello', 'isHost': isHost});
      if (!isHost) {
        sendEvent({'type': 'request_state'});
      }
      _startHeartbeat();
      _appendSystemMessage(isHost ? 'تم إنشاء الغرفة $roomCode' : 'تم الانضمام للغرفة $roomCode');
    } catch (e) {
      await disconnect();
      rethrow;
    }
  }

  void _handleIncoming(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    final senderId = data['senderId']?.toString();
    if (type == 'hello') {
      peerConnected.value = true;
      if (!isHost && data['isHost'] == true && senderId != null) {
        hostSenderId = senderId;
      }
      _appendSystemMessage('انضم صديقك إلى الغرفة!');
      sendEvent({'type': 'hello_ack', 'isHost': isHost});
      if (isHost) {
        sendEvent({'type': 'host_lock', 'locked': hostLocked.value});
      }
      if (!_eventController.isClosed) {
        _eventController.add({'type': 'peer_joined'});
      }
    } else if (type == 'hello_ack') {
      peerConnected.value = true;
      if (!isHost && data['isHost'] == true && senderId != null) {
        hostSenderId = senderId;
      }
    } else if (type == 'ping') {
      sendEvent({'type': 'pong', 'ts': data['ts']});
    } else if (type == 'pong') {
      final ts = (data['ts'] as num?)?.toInt();
      if (ts != null) {
        latencyMs.value = (DateTime.now().millisecondsSinceEpoch - ts).clamp(1, 9999);
      }
    } else if (type == 'host_lock') {
      if (hostSenderId == null || senderId == hostSenderId) {
        hostLocked.value = data['locked'] == true;
      }
    } else if (type == 'chat') {
      _appendChatEntry(
        ChatEntry(sender: 'صديقك', text: (data['msg'] ?? '').toString(), isMe: false),
      );
    } else {
      if (!_eventController.isClosed) {
        _eventController.add(data);
      }
    }
  }

  bool isSenderAuthorized(Map<String, dynamic> data) {
    if (!hostLocked.value) return true;
    final senderId = data['senderId']?.toString();
    return hostSenderId == null || senderId == hostSenderId;
  }

  void sendEvent(Map<String, dynamic> payload) {
    unawaited(_publishEncrypted(payload));
  }

  Future<void> _publishEncrypted(Map<String, dynamic> payload) async {
    final client = _client;
    if (client == null ||
        roomCode == null ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      return;
    }
    final enriched = {
      ...payload,
      'senderId': clientNonce,
    };
    final cipherJson = await _encryptEnvelope(enriched);
    final currentClient = _client;
    if (currentClient == null ||
        currentClient.connectionStatus?.state != MqttConnectionState.connected) {
      return;
    }
    final builder = MqttClientPayloadBuilder()..addString(cipherJson);
    currentClient.publishMessage(_topic, MqttQos.atLeastOnce, builder.payload!);
  }

  void sendChat(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _appendChatEntry(ChatEntry(sender: 'أنت', text: trimmed, isMe: true));
    sendEvent({'type': 'chat', 'msg': trimmed});
  }

  void _appendChatEntry(ChatEntry entry) {
    final updated = [...chatMessages.value, entry];
    chatMessages.value = updated.length > _maxChatEntries
        ? updated.sublist(updated.length - _maxChatEntries)
        : updated;
  }

  void setHostLock(bool locked) {
    if (!isHost) return;
    hostLocked.value = locked;
    sendEvent({'type': 'host_lock', 'locked': locked});
  }

  bool get canControlPlayback =>
      connectionState.value != RoomConnectionState.connected || isHost || !hostLocked.value;

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      sendEvent({'type': 'ping', 'ts': DateTime.now().millisecondsSinceEpoch});
    });
  }

  void _appendSystemMessage(String text) {
    _appendChatEntry(ChatEntry(sender: 'النظام', text: text, isMe: true));
  }

  Future<void> disconnect() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final sub = _updatesSub;
    _updatesSub = null;
    await sub?.cancel();
    try {
      _client?.disconnect();
    } catch (_) {}
    _client = null;
    roomCode = null;
    hostSenderId = null;
    peerConnected.value = false;
    latencyMs.value = null;
    connectionState.value = RoomConnectionState.disconnected;
    statusText.value = 'غير متصل بغرفة';
  }

  void dispose() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final sub = _updatesSub;
    _updatesSub = null;
    unawaited(sub?.cancel());
    try {
      _client?.disconnect();
    } catch (_) {}
    _client = null;
    roomCode = null;
    hostSenderId = null;
    _eventController.close();
  }
}
