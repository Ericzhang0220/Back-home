import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../moderation/moderation.dart';
import '../notifications/notifications_repository.dart';
import '../profile/hall_profile_navigation.dart';
import '../widgets/app_ui.dart';
import '../widgets/profile_avatar.dart';
import 'hall_post.dart';

class HallPostThreadScreen extends StatefulWidget {
  const HallPostThreadScreen({
    required this.post,
    this.authorName = 'You',
    this.authorUid,
    this.authorPhotoUrl,
    this.onOwnProfileTap,
    super.key,
  });

  final HallPost post;
  final String authorName;
  final String? authorUid;
  final String? authorPhotoUrl;
  final VoidCallback? onOwnProfileTap;

  @override
  State<HallPostThreadScreen> createState() => _HallPostThreadScreenState();
}

class _HallPostThreadScreenState extends State<HallPostThreadScreen> {
  static const _cardHorizontalInset = 20.0;

  late HallPost _post;
  late final TextEditingController _commentController;
  late final FocusNode _commentFocusNode;
  late final ScrollController _threadScrollController;

  @override
  void initState() {
    super.initState();
    ModerationStore.instance.addListener(_onModerationChanged);
    _post = widget.post;
    _commentController = TextEditingController();
    _commentFocusNode = FocusNode();
    _threadScrollController = ScrollController();
  }

  void _onModerationChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ModerationStore.instance.removeListener(_onModerationChanged);
    _commentController.dispose();
    _commentFocusNode.dispose();
    _threadScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final commentsPanelMinHeight = mediaQuery.size.height * 0.54;
    const composerOverlayHeight = 86.0;
    final composerBottomInset =
        mediaQuery.padding.bottom + mediaQuery.viewInsets.bottom;
    final commentsBottomSafeSpace =
        composerOverlayHeight + composerBottomInset + 18;

    return PopScope<HallPost>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }
        _close();
      },
      child: Scaffold(
        backgroundColor: AppColors.cream,
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            const AmbientBackground(),
            SafeArea(
              bottom: false,
              child: GestureDetector(
                onTap: _dismissKeyboard,
                behavior: HitTestBehavior.translucent,
                child: CustomScrollView(
                  controller: _threadScrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverToBoxAdapter(
                      child: _ThreadHeader(
                        post: _post,
                        onBack: _close,
                        onMore: _post.canEdit
                            ? null
                            : () => showModerationSheet(
                                context,
                                target: ReportTarget.post,
                                targetId: _post.id ?? '',
                                authorName: _post.author,
                                authorUid: _post.authorUid,
                                excerpt: _post.message,
                              ),
                        onAuthorTap: () => _openUserProfile(
                          displayName: _post.author,
                          uid: _post.authorUid,
                          photoUrl: _post.authorPhotoUrl,
                          mood: _post.mood,
                          isMe: _post.canEdit,
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          _cardHorizontalInset,
                          8,
                          _cardHorizontalInset,
                          10,
                        ),
                        child: _ThreadPostSummary(
                          post: _post,
                          onLikeTap: _toggleLike,
                          onCommentTap: _focusComposer,
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          _cardHorizontalInset,
                          4,
                          _cardHorizontalInset,
                          20,
                        ),
                        child: _CommentsPanel(
                          minHeight: commentsPanelMinHeight,
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: commentsBottomSafeSpace,
                            ),
                            child: Column(
                              children: [
                                if (_post.thread.isEmpty)
                                  _EmptyThread(onReplyTap: _focusComposer)
                                else
                                  Column(
                                    children: List.generate(_post.thread.length, (
                                      index,
                                    ) {
                                      final comment = _post.thread[index];
                                      return Padding(
                                        padding: EdgeInsets.only(
                                          bottom:
                                              index == _post.thread.length - 1
                                              ? 0
                                              : 24,
                                        ),
                                        child:
                                            ModerationStore.instance.isBlocked(
                                              comment.authorUid,
                                            )
                                            ? const _BlockedComment()
                                            : _CommentListItem(
                                                comment: comment,
                                                onMore: comment.isMe
                                                    ? null
                                                    : () => showModerationSheet(
                                                        context,
                                                        target: ReportTarget
                                                            .comment,
                                                        targetId:
                                                            '${_post.id}/${comment.id ?? index}',
                                                        authorName:
                                                            comment.author,
                                                        authorUid:
                                                            comment.authorUid,
                                                        excerpt:
                                                            comment.message,
                                                      ),
                                                controller: _commentController,
                                                onLikeTap: () =>
                                                    _toggleCommentLike(index),
                                                onTap: _focusComposer,
                                                onAuthorTap: () =>
                                                    _openUserProfile(
                                                      displayName:
                                                          comment.author,
                                                      uid: comment.authorUid,
                                                      photoUrl: comment
                                                          .authorPhotoUrl,
                                                      isMe: comment.isMe,
                                                    ),
                                              ),
                                      );
                                    }),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: _cardHorizontalInset,
              right: _cardHorizontalInset,
              bottom: composerBottomInset,
              child: _CommentComposer(
                controller: _commentController,
                focusNode: _commentFocusNode,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submitComment(),
                onSend: _submitComment,
                onTapOutside: (_) => _dismissKeyboard(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openUserProfile({
    required String displayName,
    String? uid,
    String? photoUrl,
    String? mood,
    bool isMe = false,
  }) {
    _dismissKeyboard();
    openHallProfile(
      context,
      displayName: displayName,
      uid: uid,
      currentUid: widget.authorUid,
      photoUrl: photoUrl,
      mood: mood,
      isMe: isMe,
      onOwnProfileTap: widget.onOwnProfileTap,
    );
  }

  DocumentReference<Map<String, dynamic>>? get _postRef {
    final id = _post.id;
    if (id == null) {
      return null;
    }
    return FirebaseFirestore.instance.collection('posts').doc(id);
  }

  void _toggleLike() {
    final willLike = !_post.likedByMe;
    setState(() {
      _post = _post.copyWith(
        likedByMe: willLike,
        likes: _post.likes + (willLike ? 1 : -1),
      );
    });

    final ref = _postRef;
    if (ref == null) {
      return;
    }
    final update = <String, dynamic>{
      'likes': FieldValue.increment(willLike ? 1 : -1),
    };
    final uid = widget.authorUid;
    if (uid != null) {
      update['likedBy'] = willLike
          ? FieldValue.arrayUnion([uid])
          : FieldValue.arrayRemove([uid]);
    }
    ref.update(update).ignore();
    _notifyLike(recipientUid: _post.authorUid, willLike: willLike);
  }

  /// Posts a like into the recipient's inbox, or takes it back when the like is
  /// undone. Fire and forget: the like itself has already been written, so a
  /// failure here should not surface as an error.
  void _notifyLike({
    required String? recipientUid,
    required bool willLike,
    String? commentId,
  }) {
    final postId = _post.id;
    final uid = widget.authorUid;
    if (postId == null || recipientUid == null || uid == null) {
      return;
    }

    final notifications = NotificationsRepository(uid: uid);
    final future = willLike
        ? notifications.notifyLiked(
            recipientUid: recipientUid,
            postId: postId,
            commentId: commentId,
            topic: _post.topic,
            actorName: widget.authorName,
          )
        : notifications.clearLike(
            recipientUid: recipientUid,
            postId: postId,
            commentId: commentId,
          );
    future.ignore();
  }

  void _focusComposer() {
    FocusScope.of(context).requestFocus(_commentFocusNode);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _submitComment() {
    final message = _commentController.text.trim();
    if (message.isEmpty) {
      return;
    }

    final createdAtMillis = DateTime.now().millisecondsSinceEpoch;
    final comment = HallComment(
      id: 'comment_$createdAtMillis',
      author: widget.authorName,
      message: message,
      sentAt: 'Now',
      isMe: true,
      authorUid: widget.authorUid,
      authorPhotoUrl: widget.authorPhotoUrl,
      createdAtMillis: createdAtMillis,
    );

    setState(() {
      _post = _post.copyWith(thread: [..._post.thread, comment]);
      _commentController.clear();
    });

    _updateThreadInFirestore(_post.thread);

    final postId = _post.id;
    final recipientUid = _post.authorUid;
    final uid = widget.authorUid;
    if (postId != null && recipientUid != null && uid != null) {
      NotificationsRepository(uid: uid)
          .notifyCommented(
            recipientUid: recipientUid,
            postId: postId,
            topic: _post.topic,
            actorName: widget.authorName,
          )
          .ignore();
    }

    // Keep the composer focused after sending. Closing the keyboard while the
    // thread is also scrolling changes both the viewport inset and scroll
    // extent at once, which makes the whole screen visibly jump.
    _commentFocusNode.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _toggleCommentLike(int index) {
    if (index < 0 || index >= _post.thread.length) {
      return;
    }

    final likerId = widget.authorUid;
    if (likerId == null) {
      return;
    }

    final comment = _post.thread[index];
    final willLike = !comment.likedByMe;
    final likedBy = [...comment.likedBy];
    if (willLike) {
      if (!likedBy.contains(likerId)) {
        likedBy.add(likerId);
      }
    } else {
      likedBy.remove(likerId);
    }

    final updatedComment = comment.copyWith(
      likedBy: likedBy,
      likedByMe: willLike,
      likes: (_post.thread[index].likes + (willLike ? 1 : -1))
          .clamp(0, 1 << 31)
          .toInt(),
    );
    final updatedThread = [..._post.thread];
    updatedThread[index] = updatedComment;

    setState(() {
      _post = _post.copyWith(thread: updatedThread);
    });

    _updateThreadInFirestore(updatedThread);
    _notifyLike(
      recipientUid: comment.authorUid,
      willLike: willLike,
      commentId: comment.id,
    );
  }

  void _updateThreadInFirestore(List<HallComment> thread) {
    _postRef?.update({
      'thread': thread.map((comment) => comment.toMap()).toList(),
    }).ignore();
  }

  void _scrollToBottom() {
    if (!_threadScrollController.hasClients) {
      return;
    }
    _threadScrollController.animateTo(
      _threadScrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _dismissKeyboard() {
    final focusScope = FocusScope.of(context);
    if (!focusScope.hasPrimaryFocus && focusScope.focusedChild != null) {
      focusScope.unfocus();
    }
  }

  void _close() {
    Navigator.of(context).pop(_post);
  }
}

class _CommentsPanel extends StatelessWidget {
  const _CommentsPanel({required this.child, this.minHeight});

  final Widget child;
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: minHeight == null
          ? null
          : BoxConstraints(minHeight: minHeight!),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.stroke),
      ),
      child: child,
    );
  }
}

class _EmptyThread extends StatelessWidget {
  const _EmptyThread({required this.onReplyTap});

  final VoidCallback onReplyTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.forum_outlined, size: 34, color: AppColors.muted),
            const SizedBox(height: 14),
            Text(
              'No replies yet.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Say something kind and start the thread.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onReplyTap,
              child: const Text('Write a comment'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThreadHeader extends StatelessWidget {
  const _ThreadHeader({
    required this.post,
    required this.onBack,
    required this.onAuthorTap,
    this.onMore,
  });

  final HallPost post;
  final VoidCallback onBack;
  final VoidCallback onAuthorTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 18, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
          ),
          ProfileAvatar(
            displayName: post.author,
            photoUrl: post.authorPhotoUrl,
            radius: 22,
            onTap: onAuthorTap,
            heroTag: 'hall-avatar-${post.authorUid ?? post.author}',
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    post.topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${post.author}  ·  ${post.mood}',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ),
          _CommentsBadge(count: post.comments),
          if (onMore != null)
            ModerationMoreButton(onPressed: onMore!, size: 24),
        ],
      ),
    );
  }
}

class _CommentsBadge extends StatelessWidget {
  const _CommentsBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 32),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EFEC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD7D2CC)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Text(
        '$count replies',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: const Color.fromARGB(255, 124, 53, 53),
          fontWeight: FontWeight.w700,
          letterSpacing: 0.15,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _ThreadPostSummary extends StatelessWidget {
  const _ThreadPostSummary({
    required this.post,
    required this.onLikeTap,
    required this.onCommentTap,
  });

  final HallPost post;
  final VoidCallback onLikeTap;
  final VoidCallback onCommentTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TopicChip(label: post.topic, icon: Icons.circle, iconSize: 6),
              const Spacer(),
              Text(
                (post.relativeTime).toString(),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            post.message,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Material(
                child: _ThreadAction(
                  icon: post.likedByMe
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  label: '${post.likes}',
                  onTap: onLikeTap,
                  active: post.likedByMe,
                ),
              ),
              const SizedBox(width: 18),
              _ThreadAction(
                icon: Icons.mode_comment_outlined,
                label: '${post.comments}',
                onTap: onCommentTap,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThreadAction extends StatelessWidget {
  const _ThreadAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.iconSize = 16,
    this.textSize = 16,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final double? iconSize;
  final double? textSize;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: iconSize,
            color: active ? AppColors.clay : AppColors.muted,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontSize: textSize,
              color: active ? AppColors.ink : AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentListItem extends StatelessWidget {
  const _CommentListItem({
    required this.comment,
    required this.onLikeTap,
    required this.onAuthorTap,
    this.controller,
    this.onTap,
    this.onMore,
  });

  final VoidCallback? onMore;
  final HallComment comment;
  final VoidCallback onLikeTap;
  final VoidCallback onAuthorTap;
  final TextEditingController? controller;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Stack(
      children: [
        InkWell(
          onLongPress: onMore,
          onTap: () {
            final textController = controller;
            if (textController != null) {
              textController.text = '@${comment.author} ';
              textController.selection = TextSelection.fromPosition(
                TextPosition(offset: textController.text.length),
              );
            }
            onTap?.call();
          },
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProfileAvatar(
                  displayName: comment.author,
                  photoUrl: comment.authorPhotoUrl,
                  radius: 18,
                  onTap: onAuthorTap,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              comment.author,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            comment.sentAt,
                            style: theme.textTheme.bodySmall,
                          ),
                          if (onMore != null)
                            ModerationMoreButton(onPressed: onMore!, size: 18),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        comment.message,
                        style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 0,
          bottom: -2,
          child: Material(
            child: _ThreadAction(
              icon: comment.likedByMe
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              label: '${comment.likes}',
              onTap: onLikeTap,
              active: comment.likedByMe,
              iconSize: 12,
              textSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}

class _BlockedComment extends StatelessWidget {
  const _BlockedComment();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        children: [
          const Icon(Icons.block_rounded, size: 16, color: AppColors.muted),
          const SizedBox(width: 8),
          Text(
            'Comment from a blocked user',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _CommentComposer extends StatelessWidget {
  const _CommentComposer({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onSend,
    required this.onTapOutside,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onSend;
  final TapRegionCallback onTapOutside;

  @override
  Widget build(BuildContext context) {
    final canSend = controller.text.trim().isNotEmpty;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white.withValues(alpha: 0.56)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x12000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onChanged: onChanged,
                  onEditingComplete: () {},
                  onSubmitted: onSubmitted,
                  onTapOutside: onTapOutside,
                  decoration: const InputDecoration(
                    hintText: 'Write a comment...',
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                onPressed: canSend ? onSend : null,
                icon: const Icon(Icons.arrow_upward_rounded),
                tooltip: 'Send comment',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
