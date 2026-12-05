import 'package:flutter/material.dart';

import '../moderation/moderation.dart';
import '../screens/hall_post.dart';
import 'app_ui.dart';
import 'profile_avatar.dart';

class HallPostCard extends StatelessWidget {
  const HallPostCard({
    super.key,
    required this.post,
    this.onLikeTap,
    this.onCommentTap,
    this.onEdit,
    this.onAuthorTap,
    this.onMore,
    this.embedded = false,
  });

  final HallPost post;
  final VoidCallback? onLikeTap;
  final VoidCallback? onCommentTap;
  final VoidCallback? onEdit;
  final VoidCallback? onAuthorTap;

  /// Opens Report / Block for someone else's post.
  final VoidCallback? onMore;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final content = InkWell(
      onTap: onCommentTap,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProfileAvatar(
                    displayName: post.author,
                    photoUrl: post.authorPhotoUrl,
                    radius: 22,
                    onTap: onAuthorTap,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(post.author, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(post.mood, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(post.message, style: theme.textTheme.bodyLarge),
              const SizedBox(height: 16),
              Row(
                children: [
                  _PostActionButton(
                    icon: post.likedByMe
                        ? Icons.favorite_rounded
                        : Icons.favorite_rounded,
                    label: _likesLabel(post.likes),
                    isActive: post.likedByMe,
                    onTap: onLikeTap,
                  ),
                  const Spacer(),
                  _PostActionButton(
                    icon: Icons.mode_comment_outlined,
                    label: _commentsLabel(post.comments),
                    onTap: onCommentTap,
                  ),
                  if (onMore != null) ...[
                    const SizedBox(width: 4),
                    ModerationMoreButton(onPressed: onMore!),
                  ],
                ],
              ),
            ],
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SizedBox(
              width: MediaQuery.of(context).size.width * 0.42,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  TopicChip(label: post.topic, icon: Icons.circle, iconSize: 6),
                  Text(
                    post.relativeTime,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    if (embedded) {
      return content;
    }

    return SoftCard(child: content);
  }

  String _likesLabel(int likes) => '$likes ${likes == 1 ? 'like' : 'likes'}';

  String _commentsLabel(int comments) =>
      '$comments ${comments == 1 ? 'comment' : 'comments'}';
}

class _PostActionButton extends StatelessWidget {
  const _PostActionButton({
    required this.icon,
    required this.label,
    this.onTap,
    this.isActive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: isActive ? AppColors.clay : AppColors.muted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isActive ? AppColors.ink : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
