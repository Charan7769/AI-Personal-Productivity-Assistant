import 'dart:math';

class ChatMessage {
  final String id;
  final String text;
  final bool isUser;
  final bool isError;
  final String? retryMessageId;
  final String? retryResponseId;
  final DateTime? createdAt;

  const ChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    this.isError = false,
    this.retryMessageId,
    this.retryResponseId,
    this.createdAt,
  }) : assert(
         !isUser ||
             (!isError && retryMessageId == null && retryResponseId == null),
       );

  static final Random _secureRandom = Random.secure();

  static String generateId() {
    final bytes = List<int>.generate(
      16,
      (_) => _secureRandom.nextInt(256),
      growable: false,
    );
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();

    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  factory ChatMessage.fromDatabase(Map<String, dynamic> row) {
    final id = row['id'];
    final role = row['role'];
    final text = row['message'];
    final createdAt = row['created_at'];

    if (id is! String ||
        (role != 'user' && role != 'assistant') ||
        text is! String) {
      throw const FormatException('Invalid chat message record.');
    }

    if (createdAt != null && createdAt is! String) {
      throw const FormatException('Invalid chat message timestamp.');
    }

    final parsedCreatedAt = createdAt == null
        ? null
        : DateTime.tryParse(createdAt);
    if (createdAt != null && parsedCreatedAt == null) {
      throw const FormatException('Invalid chat message timestamp.');
    }

    return ChatMessage(
      id: id,
      text: text,
      isUser: role == 'user',
      createdAt: parsedCreatedAt,
    );
  }
}
