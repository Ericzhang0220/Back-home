import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/app_ui.dart';

/// What a report points at. Sent to the `reportContent` Cloud Function, which
/// files it in the server-only `reports` collection for review.
enum ReportTarget { post, comment, user, chat }

/// Per-account list of people this user has blocked.
///
/// Blocking is applied on this device straight away: Hall posts, comments and
/// Human chats from a blocked author are hidden everywhere they are listed.
/// Every block is also sent to the server with a report so the team sees it.
class ModerationStore extends ChangeNotifier {
  ModerationStore._();

  static final ModerationStore instance = ModerationStore._();

  String _account = 'signed-out';
  Set<String> _blocked = <String>{};

  Set<String> get blockedUids => Set.unmodifiable(_blocked);

  bool isBlocked(String? uid) =>
      uid != null && uid.isNotEmpty && _blocked.contains(uid);

  String _key(String account) => 'moderation.blocked.$account';

  Future<void> loadForAccount(String account) async {
    _account = account;
    final prefs = await SharedPreferences.getInstance();
    if (_account != account) return;
    _blocked = (prefs.getStringList(_key(account)) ?? const <String>[]).toSet();
    notifyListeners();
  }

  Future<void> block(String uid) async {
    if (uid.isEmpty || _blocked.contains(uid)) return;
    _blocked = {..._blocked, uid};
    notifyListeners();
    await _persist();
  }

  Future<void> unblock(String uid) async {
    if (!_blocked.contains(uid)) return;
    _blocked = {..._blocked}..remove(uid);
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key(_account), _blocked.toList()..sort());
  }
}

const List<String> reportReasons = [
  'Spam or scam',
  'Harassment or bullying',
  'Hate speech',
  'Sexual or explicit content',
  'Self-harm or violence',
  'Something else',
];

Future<void> _sendReport({
  required ReportTarget target,
  required String targetId,
  required String reason,
  String? targetUid,
  String? excerpt,
  bool blocked = false,
}) async {
  if (Firebase.apps.isEmpty) return;
  await FirebaseFunctions.instance.httpsCallable('reportContent').call({
    'targetType': target.name,
    'targetId': targetId,
    'targetUid': targetUid,
    'reason': reason,
    'excerpt': excerpt,
    'blocked': blocked,
  });
}

/// The ⋯ sheet shown on someone else's post, comment, profile or chat:
/// Report, and Block (when the author is known).
Future<void> showModerationSheet(
  BuildContext context, {
  required ReportTarget target,
  required String targetId,
  required String authorName,
  String? authorUid,
  String? excerpt,
}) async {
  final noun = switch (target) {
    ReportTarget.post => 'post',
    ReportTarget.comment => 'comment',
    ReportTarget.user => 'profile',
    ReportTarget.chat => 'conversation',
  };
  final canBlock = authorUid != null && authorUid.isNotEmpty;
  final alreadyBlocked = ModerationStore.instance.isBlocked(authorUid);

  final choice = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    backgroundColor: AppColors.cream,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.flag_outlined, color: Colors.redAccent),
            title: Text('Report $noun'),
            subtitle: const Text(
              'Our team reviews every report within 24 hours.',
            ),
            onTap: () => Navigator.of(sheetContext).pop('report'),
          ),
          if (canBlock)
            ListTile(
              leading: Icon(
                alreadyBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                color: Colors.redAccent,
              ),
              title: Text(
                alreadyBlocked ? 'Unblock $authorName' : 'Block $authorName',
              ),
              subtitle: Text(
                alreadyBlocked
                    ? 'Show their posts, comments and messages again.'
                    : 'Hide their posts, comments and messages from you.',
              ),
              onTap: () => Navigator.of(sheetContext).pop('block'),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;

  if (choice == 'report') {
    await _reportFlow(
      context,
      target: target,
      targetId: targetId,
      targetUid: authorUid,
      excerpt: excerpt,
      noun: noun,
    );
  } else if (choice == 'block' && canBlock) {
    if (alreadyBlocked) {
      await ModerationStore.instance.unblock(authorUid);
      if (context.mounted) _toast(context, '$authorName is unblocked.');
    } else {
      await confirmAndBlock(
        context,
        uid: authorUid,
        name: authorName,
        target: target,
        targetId: targetId,
      );
    }
  }
}

Future<bool> confirmAndBlock(
  BuildContext context, {
  required String uid,
  required String name,
  ReportTarget target = ReportTarget.user,
  String? targetId,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Block $name?'),
      content: const Text(
        'You will no longer see their Hall posts, comments or messages. '
        'They are not told that you blocked them.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Block'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  await ModerationStore.instance.block(uid);
  unawaited(
    _sendReport(
      target: target,
      targetId: targetId ?? uid,
      targetUid: uid,
      reason: 'Blocked by user',
      blocked: true,
    ).catchError((Object _) {}),
  );
  if (context.mounted) _toast(context, '$name is blocked.');
  return true;
}

Future<void> _reportFlow(
  BuildContext context, {
  required ReportTarget target,
  required String targetId,
  required String noun,
  String? targetUid,
  String? excerpt,
}) async {
  final reason = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    backgroundColor: AppColors.cream,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Why are you reporting this $noun?',
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
          ),
          for (final reason in reportReasons)
            ListTile(
              title: Text(reason),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(sheetContext).pop(reason),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (reason == null || !context.mounted) return;
  try {
    await _sendReport(
      target: target,
      targetId: targetId,
      targetUid: targetUid,
      reason: reason,
      excerpt: excerpt,
    );
    if (context.mounted) {
      _toast(context, 'Thanks — your report was sent to the Back Home team.');
    }
  } catch (_) {
    if (context.mounted) {
      _toast(context, 'Could not send the report. Please try again.');
    }
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Small ⋯ button that opens [showModerationSheet].
class ModerationMoreButton extends StatelessWidget {
  const ModerationMoreButton({
    super.key,
    required this.onPressed,
    this.size = 20,
  });

  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: 'Report or block',
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      icon: Icon(Icons.more_horiz_rounded, size: size, color: AppColors.muted),
    );
  }
}
