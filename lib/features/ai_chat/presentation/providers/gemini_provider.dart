import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/gemini_service.dart';

final geminiServiceProvider = Provider<GeminiChatService>((ref) {
  return GeminiService();
});
