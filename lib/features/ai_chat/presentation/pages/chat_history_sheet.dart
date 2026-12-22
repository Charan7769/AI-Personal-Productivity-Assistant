import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../auth/data/repositories/auth_repository.dart';
import '../../domain/models/chat_session.dart';
import '../providers/chat_history_provider.dart';

class ChatHistorySheet extends ConsumerWidget {
  const ChatHistorySheet({
    super.key,
    required this.height,
    required this.userId,
  });

  final double height;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);
    if (authState.isLoading || authState.valueOrNull?.uid != userId) {
      return SizedBox(
        height: height,
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    final controllerProvider = chatHistoryControllerProvider(userId);
    final state = ref.watch(controllerProvider);
    final theme = Theme.of(context);
    return SizedBox(
      width: double.infinity,
      height: height,
      child: Material(
        color: theme.colorScheme.surface,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.history_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Your conversations',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close history',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    if (state.historyError != null)
                      _HistoryError(
                        message: state.historyError!,
                        onRetry: () => ref
                            .read(controllerProvider.notifier)
                            .retryHistoryLoad(),
                      ),
                    Expanded(
                      child: state.isInitializing || state.isLoadingSessions
                          ? const Center(
                              key: ValueKey('history-loading'),
                              child: CircularProgressIndicator(),
                            )
                          : state.conversations.isEmpty
                          ? _EmptyHistory(
                              onCreate: () => _createConversation(context, ref),
                            )
                          : _ConversationList(
                              state: state,
                              onOpen: (session) =>
                                  _openConversation(context, ref, session),
                              onRename: (session) =>
                                  _renameConversation(context, ref, session),
                              onDelete: (session) =>
                                  _deleteConversation(context, ref, session),
                              onLoadMore: () => ref
                                  .read(controllerProvider.notifier)
                                  .loadMoreSessions(),
                            ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('history-new-chat'),
                    onPressed:
                        state.isSending ||
                            state.isInitializing ||
                            state.isLoadingMessages
                        ? null
                        : () => _createConversation(context, ref),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('New Chat'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createConversation(BuildContext context, WidgetRef ref) async {
    if (!context.mounted ||
        ref.read(authStateProvider).valueOrNull?.uid != userId) {
      return;
    }
    final created = await ref
        .read(chatHistoryControllerProvider(userId).notifier)
        .createNewConversation();
    if (created &&
        context.mounted &&
        ref.read(authStateProvider).valueOrNull?.uid == userId) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openConversation(
    BuildContext context,
    WidgetRef ref,
    ChatSession session,
  ) async {
    if (!context.mounted ||
        ref.read(authStateProvider).valueOrNull?.uid != userId) {
      return;
    }
    final opened = await ref
        .read(chatHistoryControllerProvider(userId).notifier)
        .openConversation(session.id);
    if (opened &&
        context.mounted &&
        ref.read(authStateProvider).valueOrNull?.uid == userId) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _renameConversation(
    BuildContext context,
    WidgetRef ref,
    ChatSession session,
  ) async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) =>
          _RenameConversationDialog(initialTitle: session.displayTitle),
    );
    if (title == null ||
        !context.mounted ||
        ref.read(authStateProvider).valueOrNull?.uid != userId) {
      return;
    }

    await ref
        .read(chatHistoryControllerProvider(userId).notifier)
        .renameConversation(sessionId: session.id, title: title);
  }

  Future<void> _deleteConversation(
    BuildContext context,
    WidgetRef ref,
    ChatSession session,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete conversation?'),
        content: Text(
          '“${session.displayTitle}” and its messages will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete'),
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !context.mounted ||
        ref.read(authStateProvider).valueOrNull?.uid != userId) {
      return;
    }

    await ref
        .read(chatHistoryControllerProvider(userId).notifier)
        .deleteConversation(session.id);
  }
}

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename conversation'),
      content: TextField(
        key: const ValueKey('rename-title-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Conversation title'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ConversationList extends StatelessWidget {
  const _ConversationList({
    required this.state,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
    required this.onLoadMore,
  });

  final ChatHistoryState state;
  final ValueChanged<ChatSession> onOpen;
  final ValueChanged<ChatSession> onRename;
  final ValueChanged<ChatSession> onDelete;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 3, 16, 20),
      itemCount:
          state.conversations.length +
          (state.hasMoreSessions || state.isLoadingMoreSessions ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index == state.conversations.length) {
          return Center(
            child: TextButton(
              onPressed: state.isLoadingMoreSessions ? null : onLoadMore,
              child: state.isLoadingMoreSessions
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Load older conversations'),
            ),
          );
        }

        final session = state.conversations[index];
        final isActive = session.id == state.activeSession?.id;
        return Material(
          color: isActive
              ? theme.colorScheme.primary.withValues(alpha: 0.1)
              : theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.55 : 0.6,
                ),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap:
                state.isSending ||
                    state.isInitializing ||
                    state.isLoadingMessages
                ? null
                : () => onOpen(session),
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 13, 5, 13),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.forum_outlined,
                      size: 19,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Last active ${DateFormat.yMMMd().add_jm().format(session.updatedAt.toLocal())}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Rename ${session.displayTitle}',
                    onPressed:
                        state.isSending ||
                            state.isInitializing ||
                            state.isLoadingMessages
                        ? null
                        : () => onRename(session),
                    icon: const Icon(Icons.edit_outlined, size: 19),
                  ),
                  IconButton(
                    tooltip: 'Delete ${session.displayTitle}',
                    onPressed:
                        state.isSending ||
                            state.isInitializing ||
                            state.isLoadingMessages
                        ? null
                        : () => onDelete(session),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.onCreate});

  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.forum_outlined,
              size: 42,
              color: theme.colorScheme.primary.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 13),
            Text(
              'No conversations yet',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Your saved chats will appear here.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 17),
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Start a conversation'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryError extends StatelessWidget {
  const _HistoryError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(13),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: theme.colorScheme.onErrorContainer,
                size: 19,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
    );
  }
}
