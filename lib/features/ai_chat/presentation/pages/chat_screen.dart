import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/data/repositories/auth_repository.dart';
import '../providers/chat_history_provider.dart';
import 'chat_history_sheet.dart';
import '../widgets/assistant_avatar.dart';
import '../widgets/message_bubble.dart';
import '../widgets/thinking_indicator.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  static const _suggestions = <({String text, IconData icon})>[
    (text: 'Help me organize my day.', icon: Icons.today_rounded),
    (
      text: 'Summarize my latest emails.',
      icon: Icons.mark_email_unread_rounded,
    ),
    (text: 'Help me manage my tasks.', icon: Icons.task_alt_rounded),
    (text: 'What should I focus on today?', icon: Icons.center_focus_strong),
  ];

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  ChatHistoryController? _controllerFor(String userId) {
    if (ref.read(authStateProvider).valueOrNull?.uid != userId) return null;
    return ref.read(chatHistoryControllerProvider(userId).notifier);
  }

  ChatHistoryState _stateFor(String userId) =>
      ref.read(chatHistoryControllerProvider(userId));

  Future<void> _sendMessage(String userId) async {
    final controller = _controllerFor(userId);
    if (controller == null) return;
    final text = _controller.text.trim();
    final chatState = ref.read(chatHistoryControllerProvider(userId));
    if (text.isEmpty ||
        chatState.isSending ||
        chatState.isInitializing ||
        chatState.isLoadingMessages) {
      return;
    }

    _controller.clear();
    _focusNode.unfocus();
    _scrollToBottom();
    await controller.sendMessage(text);
  }

  Future<void> _retryMessage(String userId, String messageId) async {
    final controller = _controllerFor(userId);
    if (controller == null ||
        ref.read(chatHistoryControllerProvider(userId)).isSending) {
      return;
    }
    _focusNode.unfocus();
    _scrollToBottom();
    await controller.retryMessage(messageId);
  }

  void _selectSuggestion(String userId, String text) {
    final controller = _controllerFor(userId);
    if (controller == null ||
        ref.read(chatHistoryControllerProvider(userId)).isSending) {
      return;
    }

    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focusNode.requestFocus();
  }

  Future<void> _createNewConversation(String userId) async {
    final controller = _controllerFor(userId);
    if (controller == null) return;
    final created = await controller.createNewConversation();
    if (!mounted ||
        ref.read(authStateProvider).valueOrNull?.uid != userId ||
        !created) {
      if (mounted) {
        if (ref.read(authStateProvider).valueOrNull?.uid != userId) return;
        final error = _stateFor(userId).historyError;
        if (error != null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(error)));
        }
      }
      return;
    }

    _controller.clear();
    _focusNode.unfocus();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _openHistory(String userId) async {
    if (ref.read(authStateProvider).valueOrNull?.uid != userId) return;
    final screenSize = MediaQuery.sizeOf(context);
    final requestedHeight = screenSize.height * 0.82;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChatHistorySheet(height: requestedHeight, userId: userId),
    );
  }

  Future<void> _copyResponse(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Response copied'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  PreferredSizeWidget _buildHeader(bool isDark, String userId) {
    final chatState = _stateFor(userId);
    final isLoading =
        chatState.isSending ||
        chatState.isInitializing ||
        chatState.isLoadingMessages;
    return AppBar(
      backgroundColor: isDark
          ? const Color(0xFF0D0E16)
          : const Color(0xFFF8F7FC),
      surfaceTintColor: Colors.transparent,
      titleSpacing: 0,
      title: Row(
        children: [
          const AssistantAvatar(size: 38),
          const SizedBox(width: 11),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Productivity Assistant',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: Color(0xFF55D6A0),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Ready to help',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'New Chat',
          onPressed: isLoading ? null : () => _createNewConversation(userId),
          icon: const Icon(Icons.add_comment_outlined),
        ),
        IconButton(
          tooltip: 'History',
          onPressed: chatState.isSending ? null : () => _openHistory(userId),
          icon: const Icon(Icons.history_rounded),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildHistoryError(String userId, String message) {
    final theme = Theme.of(context);
    return Center(
      key: const ValueKey('chat-history-error'),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 40,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              'Could not load this conversation',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('chat-history-retry'),
              onPressed: () => _controllerFor(userId)?.retryHistoryLoad(),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark, String userId) {
    final theme = Theme.of(context);
    final surface = isDark
        ? const Color(0xFF171927)
        : Colors.white.withValues(alpha: 0.82);

    return SingleChildScrollView(
      key: const ValueKey('empty-chat'),
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(
                              0xFF8277F0,
                            ).withValues(alpha: isDark ? 0.2 : 0.13),
                            blurRadius: 35,
                            spreadRadius: 3,
                          ),
                        ],
                      ),
                      child: const AssistantAvatar(size: 68),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'YOUR PRODUCTIVITY PARTNER',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: const Color(0xFF8F80F2),
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Text(
                'Make room for\nwhat matters.',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 11),
              Text(
                'Plan your day, find clarity, and turn a busy list into a thoughtful next step.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 25),
              Text(
                'A good place to start',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 11),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cardWidth = (constraints.maxWidth - 10) / 2;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final suggestion in _suggestions)
                        SizedBox(
                          width: cardWidth,
                          child: Material(
                            color: surface,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              onTap: () =>
                                  _selectSuggestion(userId, suggestion.text),
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 82,
                                ),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: theme.colorScheme.outlineVariant
                                        .withValues(alpha: 0.42),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      suggestion.icon,
                                      size: 19,
                                      color: const Color(0xFF8F80F2),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        suggestion.text,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                              height: 1.3,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 13),
              Center(
                child: Text(
                  'Tap a suggestion to edit it before sending',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConversation(ChatHistoryState chatState, String userId) {
    return ListView.builder(
      key: const ValueKey('chat-conversation'),
      controller: _scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 20),
      itemCount: chatState.messages.length + (chatState.isSending ? 1 : 0),
      itemBuilder: (context, index) {
        if (chatState.isSending && index == chatState.messages.length) {
          return ThinkingIndicator(
            key: const ValueKey('thinking-indicator'),
            isRetrying: chatState.isRetrying,
          );
        }

        final message = chatState.messages[index];
        return MessageBubble(
          key: ValueKey(message.id),
          message: message,
          onCopy: !message.isUser && !message.isError
              ? () => _copyResponse(message.text)
              : null,
          onRetry: message.isError && message.retryMessageId != null
              ? () => _retryMessage(userId, message.retryMessageId!)
              : null,
          isRetrying:
              chatState.isRetrying &&
              message.retryMessageId == chatState.activeRequestId,
        );
      },
    );
  }

  Widget _buildComposer(bool isDark, bool isLoading, String userId) {
    final theme = Theme.of(context);
    final surface = isDark
        ? const Color(0xFF171A27)
        : Colors.white.withValues(alpha: 0.94);

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF0D0E16).withValues(alpha: 0.96)
              : const Color(0xFFF8F7FC).withValues(alpha: 0.97),
          border: Border(
            top: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.34),
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: _focusNode.hasFocus
                        ? const Color(0xFF8F80F2).withValues(alpha: 0.7)
                        : theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.42,
                          ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.12 : 0.035,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: TextField(
                  key: const ValueKey('chat-composer'),
                  controller: _controller,
                  focusNode: _focusNode,
                  enabled: !isLoading,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(userId),
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  decoration: InputDecoration(
                    hintText: 'Ask anything…',
                    filled: false,
                    hintStyle: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.72,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 17,
                      vertical: 13,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (context, value, _) {
                final canSend = !isLoading && value.text.trim().isNotEmpty;
                return AnimatedScale(
                  scale: canSend ? 1 : 0.94,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: IconButton.filled(
                    tooltip: 'Send message',
                    onPressed: canSend ? () => _sendMessage(userId) : null,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: const Color(0xFF8173ED),
                      disabledBackgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      foregroundColor: Colors.white,
                      disabledForegroundColor: theme
                          .colorScheme
                          .onSurfaceVariant
                          .withValues(alpha: 0.55),
                    ),
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _transition(Widget child, Animation<double> animation) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final slide = Tween<Offset>(
      begin: const Offset(0, 0.025),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(position: slide, child: child),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final userId = authState.valueOrNull?.uid;
    ref.listen(authStateProvider, (previous, next) {
      if (previous?.valueOrNull?.uid != next.valueOrNull?.uid) {
        _controller.clear();
        _focusNode.unfocus();
      }
    });

    if (authState.isLoading || userId == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final chatProvider = chatHistoryControllerProvider(userId);
    final chatState = ref.watch(chatProvider);
    ref.listen<ChatHistoryState>(chatProvider, (previous, next) {
      if (previous == null ||
          previous.activeSession?.id != next.activeSession?.id ||
          previous.messages.length != next.messages.length) {
        _scrollToBottom();
      }
    });

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final background = isDark
        ? const Color(0xFF0D0E16)
        : const Color(0xFFF8F7FC);

    return Scaffold(
      backgroundColor: background,
      appBar: _buildHeader(isDark, userId),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? const [Color(0xFF10121D), Color(0xFF0B0C13)]
                : const [Color(0xFFF9F8FE), Color(0xFFF2F3FA)],
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                transitionBuilder: _transition,
                child: chatState.isInitializing || chatState.isLoadingMessages
                    ? const Center(
                        key: ValueKey('chat-history-loading'),
                        child: CircularProgressIndicator(),
                      )
                    : chatState.historyError != null &&
                          chatState.messages.isEmpty
                    ? _buildHistoryError(userId, chatState.historyError!)
                    : chatState.messages.isEmpty
                    ? _buildEmptyState(isDark, userId)
                    : _buildConversation(chatState, userId),
              ),
            ),
            _buildComposer(
              isDark,
              chatState.isSending ||
                  chatState.isInitializing ||
                  chatState.isLoadingMessages,
              userId,
            ),
          ],
        ),
      ),
    );
  }
}
