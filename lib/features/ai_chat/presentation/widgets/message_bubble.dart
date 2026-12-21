import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_message.dart';
import 'assistant_avatar.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.onCopy,
    this.onRetry,
    this.isRetrying = false,
  });

  final ChatMessage message;
  final VoidCallback? onCopy;
  final VoidCallback? onRetry;
  final bool isRetrying;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final userGradient = [const Color(0xFF7167E8), const Color(0xFF4F72D8)];
    final assistantSurface = isDark
        ? const Color(0xFF171A28)
        : const Color(0xFFF2F1F8);
    final errorSurface = isDark
        ? const Color(0xFF2A1B28)
        : const Color(0xFFFFF0F2);
    final foreground = message.isUser
        ? Colors.white
        : theme.colorScheme.onSurface;

    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.82,
      ),
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 9),
      decoration: BoxDecoration(
        gradient: message.isUser
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: userGradient,
              )
            : null,
        color: message.isUser
            ? null
            : message.isError
            ? errorSurface
            : assistantSurface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(19),
          topRight: const Radius.circular(19),
          bottomLeft: Radius.circular(message.isUser ? 19 : 5),
          bottomRight: Radius.circular(message.isUser ? 5 : 19),
        ),
        border: message.isUser
            ? null
            : Border.all(
                color: message.isError
                    ? theme.colorScheme.error.withValues(alpha: 0.22)
                    : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
        boxShadow: message.isUser
            ? [
                BoxShadow(
                  color: const Color(0xFF625ED0).withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 7),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message.isError)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            )
          else if (message.isUser)
            Text(
              message.text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: foreground,
                height: 1.5,
              ),
            )
          else
            _MarkdownMessage(text: message.text),
          if (message.isError && message.retryMessageId != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: ValueKey('retry-${message.retryMessageId}'),
                onPressed: isRetrying ? null : onRetry,
                icon: isRetrying
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 17),
                label: Text(isRetrying ? 'Retrying…' : 'Retry'),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                ),
              ),
            ),
          ] else if (!message.isUser && !message.isError && onCopy != null)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Copy response',
                onPressed: onCopy,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 34),
                icon: const Icon(Icons.copy_rounded),
              ),
            ),
        ],
      ),
    );

    final row = Row(
      mainAxisAlignment: message.isUser
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (!message.isUser) ...[
          const Padding(
            padding: EdgeInsets.only(bottom: 3),
            child: AssistantAvatar(size: 28),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(child: bubble),
      ],
    );

    final aligned = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: row,
    );

    if (MediaQuery.disableAnimationsOf(context)) {
      return aligned;
    }

    return TweenAnimationBuilder<double>(
      key: ValueKey('message-entry-${message.id}'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: aligned,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

class _MarkdownMessage extends StatelessWidget {
  const _MarkdownMessage({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final codeSurface = isDark
        ? const Color(0xFF0D101B)
        : const Color(0xFFE7E8F1);
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      height: 1.55,
      fontSize: 15,
    );

    return MarkdownBody(
      data: text,
      selectable: true,
      styleSheet: MarkdownStyleSheet(
        p: bodyStyle,
        pPadding: EdgeInsets.zero,
        h1: theme.textTheme.headlineSmall?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        h2: theme.textTheme.titleLarge?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        h3: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        h1Padding: const EdgeInsets.only(bottom: 6),
        h2Padding: const EdgeInsets.only(bottom: 5),
        h3Padding: const EdgeInsets.only(bottom: 4),
        strong: const TextStyle(fontWeight: FontWeight.w700),
        em: const TextStyle(fontStyle: FontStyle.italic),
        code: TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
          color: isDark ? const Color(0xFFC9BCFF) : const Color(0xFF4C438F),
          backgroundColor: codeSurface,
        ),
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: codeSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        blockSpacing: 10,
        blockquote: bodyStyle,
        blockquotePadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 5,
        ),
        blockquoteDecoration: BoxDecoration(
          color: theme.colorScheme.primary.withValues(alpha: 0.08),
          border: Border(
            left: BorderSide(color: theme.colorScheme.primary, width: 3),
          ),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      builders: {
        'pre': _HorizontalCodeBlockBuilder(color: theme.colorScheme.onSurface),
      },
    );
  }
}

class _HorizontalCodeBlockBuilder extends MarkdownElementBuilder {
  _HorizontalCodeBlockBuilder({required this.color});

  final Color color;

  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SelectableText(
        element.textContent.trimRight(),
        style: TextStyle(
          color: color,
          fontFamily: 'monospace',
          fontSize: 13,
          height: 1.55,
        ),
      ),
    );
  }
}
