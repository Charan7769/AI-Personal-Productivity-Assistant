import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'gemini_provider.dart';

final chatProvider =
    StateNotifierProvider<ChatNotifier, List<String>>((ref) {
  return ChatNotifier(ref);
});

class ChatNotifier extends StateNotifier<List<String>> {
  final Ref ref;

  ChatNotifier(this.ref) : super([]);

  Future<void> sendMessage(String message) async {
    if (message.trim().isEmpty) {
      return;
    }

    state = [
      ...state,
      'You: $message',
    ];

    try {
      final gemini = ref.read(geminiServiceProvider);

      final reply = await gemini.sendMessage(message);

      state = [
        ...state,
        'Gemini: $reply',
      ];
    } catch (e) {
      state = [
        ...state,
        'Gemini: Unable to get a response.\n$e',
      ];
    }
  }
}