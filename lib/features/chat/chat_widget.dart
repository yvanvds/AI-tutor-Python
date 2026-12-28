import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/features/chat/mcq_options_widget.dart';
import 'package:ai_tutor_python/features/chat/widgets/chat_action_notice.dart';
import 'package:ai_tutor_python/features/chat/widgets/chat_header.dart';
import 'package:ai_tutor_python/features/chat/widgets/chat_system_pill.dart';
import 'package:ai_tutor_python/features/chat/widgets/composer_continue.dart';
import 'package:ai_tutor_python/features/chat/widgets/composer_idle.dart';
import 'package:ai_tutor_python/features/chat/widgets/composer_mcq_disabled.dart';
import 'package:ai_tutor_python/features/chat/widgets/composer_thinking.dart';
import 'package:ai_tutor_python/features/chat/widgets/role_chip.dart';
import 'package:ai_tutor_python/features/chat/widgets/student_bubble.dart';
import 'package:ai_tutor_python/features/chat/widgets/tutor_bubble.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/l10n/chat_notice_text.dart';
import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/chat/chat_notice.dart';
import 'package:ai_tutor_python/services/chat/chat_service.dart';
import 'package:ai_tutor_python/services/translation/localized_text.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flyer_chat_text_stream_message/flyer_chat_text_stream_message.dart';

class ChatWidget extends ConsumerStatefulWidget {
  const ChatWidget({super.key, this.overMessages});

  /// Laid over the messages, under the header: what the page puts up over
  /// the chat — the session, its badge notice (#283). Positioned in a
  /// [Stack] the size of the message list.
  final Widget? overMessages;

  @override
  ConsumerState<ChatWidget> createState() => _ChatWidgetState();
}

class _ChatWidgetState extends ConsumerState<ChatWidget> {
  bool _didInit = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      if (!mounted || _didInit) return;
      _didInit = true;
      ref.read(tutorServiceProvider.notifier).initializeSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const ChatHeader(),
        Expanded(
          child: widget.overMessages == null
              ? _ChatBody()
              : Stack(
                  fit: StackFit.expand,
                  children: [_ChatBody(), widget.overMessages!],
                ),
        ),
      ],
    );
  }
}

class _ChatBody extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tutorState = ref.watch(tutorServiceProvider);
    final mcqPending = ref.watch(mcqPendingProvider);
    final streamState = ref.watch(streamStateProvider);
    final chat = ref.read(chatServiceProvider);

    return Chat(
      theme: ChatTheme.fromThemeData(Theme.of(context)).copyWith(
        colors: ChatColors.fromThemeData(Theme.of(context))
            .copyWith(surface: AppColors.ink1),
      ),
      chatController: chat.controller,
      currentUserId: 'You',
      onMessageSend: (text) async {
        chat.addMessage(text);
        await ref
            .read(tutorServiceProvider.notifier)
            .handleStudentMessage(text);
      },
      builders: Builders(
        composerBuilder: (context) {
          if (tutorState == TutorState.working) {
            return const ComposerThinking();
          } else if (tutorState == TutorState.hasFollowUp) {
            return const ComposerContinue();
          } else if (mcqPending) {
            return const ComposerMcqDisabled();
          } else {
            return const ComposerIdle();
          }
        },
        chatAnimatedListBuilder: (context, itemBuilder) {
          return ChatAnimatedListReversed(itemBuilder: itemBuilder);
        },
        textMessageBuilder:
            (
              context,
              message,
              index, {
              required bool isSentByMe,
              MessageGroupStatus? groupStatus,
            }) => Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
              child: isSentByMe
                  ? StudentBubble(
                      text: message.text,
                      createdAt: message.createdAt,
                    )
                  : TutorBubble(
                      text: message.text,
                      role: tutorRoleFromMetadata(message.metadata),
                      createdAt: message.createdAt,
                    ),
            ),
        textStreamMessageBuilder:
            (
              context,
              message,
              index, {
              required bool isSentByMe,
              MessageGroupStatus? groupStatus,
            }) => Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.82,
                  ),
                  child: FlyerChatTextStreamMessage(
                    index: index,
                    message: message,
                    streamState: streamState,
                    mode: TextStreamMessageMode.instantMarkdown,
                    receivedBackgroundColor: AppColors.ink1,
                    borderRadius: BorderRadius.circular(AppRadius.bubble),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    receivedTextStyle: TextStyle(
                      color: AppColors.fg,
                      fontSize: 14,
                      height: 1.55,
                    ),
                    loadingText: AppLocalizations.of(context)
                        .chat_loading_thinking,
                  ),
                ),
              ),
            ),
        systemMessageBuilder:
            (
              context,
              message,
              index, {
              required bool isSentByMe,
              MessageGroupStatus? groupStatus,
            }) => Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
              child: _NoticePill(message: message),
            ),
        customMessageBuilder:
            (
              context,
              message,
              index, {
              required bool isSentByMe,
              MessageGroupStatus? groupStatus,
            }) {
              if (message.metadata?['kind'] == 'mcq_options') {
                return McqOptionsWidget(message: message);
              }
              return const SizedBox.shrink();
            },
      ),
      resolveUser: (UserID id) async {
        final l = AppLocalizations.of(context);
        return User(
          id: id,
          name: id == 'You' ? l.chat_userName_you : l.chat_tutorName,
        );
      },
    );
  }
}

/// A system pill. It carries a [ChatNotice] rather than text (issue #23),
/// resolved against the current locale so a language switch re-renders it.
/// A notice about a goal names that goal in the app language: its
/// translation when there is one, else the Dutch title, without a notice
/// (#211).
class _NoticePill extends ConsumerWidget {
  const _NoticePill({required this.message});

  final SystemMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = ChatNotice.fromJson(
      message.metadata?[ChatNotice.metadataKey],
    );
    if (notice == null) return ChatSystemPill(text: message.text);
    final l = AppLocalizations.of(context);
    // A page question that did not count as the answer to the question
    // waiting in the chat (#324): the way back to that question is one
    // click, right under the reply.
    if (notice.kind == ChatNoticeKind.pageQuestionNotAnAnswer) {
      return ChatActionNotice(
        text: l.chatNotice(notice),
        actionLabel: l.chat_notice_toQuestion_button,
        onAction: () =>
            ref.read(modeProvider.notifier).state = SessionMode.practice,
      );
    }
    // Nothing left after the subgoal the student chose (#400): the next
    // choice is made in the Leerpad, one click away.
    if (notice.kind == ChatNoticeKind.chooseNextSubgoal) {
      return ChatActionNotice(
        text: l.chatNotice(notice),
        actionLabel: l.chat_notice_toLearningPath_button,
        onAction: () => ref.read(sectionProvider.notifier).state = Section.map,
      );
    }
    final goalId = notice.goalId;
    final shown = goalId == null || notice.args.isEmpty
        ? notice
        : notice.withGoalTitle(
            ref
                .watch(localizedGoalByIdOf(goalId, title: notice.args.first))
                .title,
          );
    return ChatSystemPill(
      text: l.chatNotice(
        shown,
        standalone: ref.watch(appModeProvider) is StandaloneMode,
      ),
    );
  }
}
