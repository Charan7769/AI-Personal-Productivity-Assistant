class ChatSession {
  const ChatSession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? title;
  final DateTime? createdAt;
  final DateTime updatedAt;

  String get displayTitle {
    final trimmedTitle = title?.trim();
    return trimmedTitle == null || trimmedTitle.isEmpty
        ? 'New Chat'
        : trimmedTitle;
  }

  factory ChatSession.fromDatabase(Map<String, dynamic> row) {
    final id = row['id'];
    final title = row['title'];
    final createdAt = row['created_at'];
    final updatedAt = row['updated_at'];

    if (id is! String || updatedAt is! String) {
      throw const FormatException('Invalid chat session record.');
    }

    if (title != null && title is! String) {
      throw const FormatException('Invalid chat session title.');
    }

    if (createdAt != null && createdAt is! String) {
      throw const FormatException('Invalid chat session timestamp.');
    }

    final parsedCreatedAt = createdAt == null
        ? null
        : DateTime.tryParse(createdAt);
    final parsedUpdatedAt = DateTime.tryParse(updatedAt);

    if ((createdAt != null && parsedCreatedAt == null) ||
        parsedUpdatedAt == null) {
      throw const FormatException('Invalid chat session timestamp.');
    }

    return ChatSession(
      id: id,
      title: title as String?,
      createdAt: parsedCreatedAt,
      updatedAt: parsedUpdatedAt,
    );
  }

  ChatSession copyWith({String? title, DateTime? updatedAt}) {
    return ChatSession(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
