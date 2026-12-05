import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../audio/background_music_controller.dart';
import '../auth/app_auth_controller.dart';
import '../auth/display_name_dialog.dart';
import '../chat/human_friends_repository.dart';
import '../mood/mood_repository.dart';
import '../notifications/notifications_repository.dart';
import '../profile/profile_stats.dart';
import '../settings/app_settings_controller.dart';
import '../widgets/app_ui.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/settings_gear_icon.dart';
import '../widgets/swipe_back_page_route.dart';
import '../widgets/weather_settings_controls.dart';
import '../keyboard/keyboard_host.dart';
import 'inventory_screen.dart';
import 'mood_calendar_screen.dart';
import 'notifications_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    required this.settingsController,
    required this.musicController,
    required this.authController,
    this.showBackButton = false,
    super.key,
  });

  final AppSettingsController settingsController;
  final BackgroundMusicController musicController;
  final AppAuthController authController;
  final bool showBackButton;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final ImagePicker _imagePicker = ImagePicker();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.settingsController,
        widget.musicController,
        widget.authController,
      ]),
      builder: (context, _) {
        final currentUser = widget.authController.currentUser;
        final profileName = currentUser?.displayName?.trim().isNotEmpty == true
            ? currentUser!.displayName!.trim()
            : currentUser?.phoneNumber ?? 'Your account';
        final accountHint =
            currentUser?.email ??
            currentUser?.phoneNumber ??
            'Signed in and saved on this device.';

        return AppPage(
          title: '',
          subtitle: '',
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showBackButton) const BackButton(),
              currentUser == null
                  ? IconButton(
                      padding: const EdgeInsets.only(right: 6),
                      icon: const Icon(Icons.mail_outline),
                      tooltip: 'Notifications',
                      onPressed: _openNotifications,
                    )
                  : _MailboxButton(
                      uid: currentUser.uid,
                      onPressed: _openNotifications,
                    ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (KeyboardStoreScope.maybeOf(context) case final store?)
                IconButton(
                  icon: const Icon(Icons.inventory_2_outlined),
                  tooltip: 'My inventory',
                  onPressed: () => Navigator.of(context).push(
                    SwipeBackPageRoute<void>(
                      builder: (_) => InventoryScreen(store: store),
                    ),
                  ),
                ),
              IconButton(
                icon: const SettingsGearIcon(),
                tooltip: 'Profile settings',
                onPressed: _openSettings,
              ),
            ],
          ),
          children: [
            if (currentUser == null)
              _ProfileIdentityHeader(
                key: const ValueKey('profile-identity-signed-out'),
                displayName: profileName,
                accountHint: accountHint,
                photoUrl: null,
                localPhotoPath: widget.authController.localProfilePhotoPath,
                initialBio: '',
                isAvatarBusy: widget.authController.isBusy,
                onPickPhoto: null,
              )
            else
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('users')
                    .doc(currentUser.uid)
                    .snapshots(),
                builder: (context, snapshot) {
                  final profileData = snapshot.data?.data();
                  final rawBio = profileData?['bio'];
                  final bio = rawBio is String ? rawBio.trim() : '';
                  // A non-empty legacy bio predates the explicit flag but is
                  // still proof that the first edit already happened.
                  final hasEditedBio =
                      profileData?['hasEditedBio'] == true || bio.isNotEmpty;
                  return _ProfileIdentityHeader(
                    key: ValueKey('profile-identity-${currentUser.uid}'),
                    displayName: profileName,
                    accountHint: accountHint,
                    photoUrl: currentUser.photoURL,
                    localPhotoPath: widget.authController.localProfilePhotoPath,
                    initialBio: bio,
                    hasEditedBio: hasEditedBio,
                    isAvatarBusy: widget.authController.isBusy,
                    onPickPhoto: _pickProfilePhoto,
                    onSaveBio: widget.authController.updateProfileBio,
                  );
                },
              ),
            const SizedBox(height: 20),
            _ProfileStatsRow(
              uid: currentUser?.uid,
              showLikes: true,
              showFriends: true,
              showActive: true,
              tint: const Color(0xFFF7DFC8),
            ),
            const SizedBox(height: 28),
            const SectionHeader(
              title: 'Your mood record for the past week:',
              titleSize: 20,
              subtitle: '',
            ),
            _HappinessIndexCard(
              isInteractive: true,
              uid: currentUser?.uid,
              onTap: () async {
                await Navigator.of(context).push(
                  SwipeBackPageRoute<void>(
                    builder: (_) => MoodCalendarScreen(uid: currentUser?.uid),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _openNotifications() async {
    final uid = widget.authController.currentUser?.uid;
    await Navigator.of(context).push(
      SwipeBackPageRoute<void>(
        builder: (_) => NotificationsScreen(
          friendsRepository: uid == null
              ? null
              : HumanFriendsRepository(uid: uid),
          notificationsRepository: uid == null
              ? null
              : NotificationsRepository(uid: uid),
        ),
      ),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      SwipeBackPageRoute<void>(
        builder: (_) => _ProfileSettingsScreen(
          settingsController: widget.settingsController,
          musicController: widget.musicController,
          authController: widget.authController,
        ),
      ),
    );
  }

  Future<void> _pickProfilePhoto() async {
    final pickedImage = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 86,
    );
    if (pickedImage == null) {
      return;
    }

    try {
      await widget.authController.updateProfilePhoto(File(pickedImage.path));
      if (!mounted) {
        return;
      }
      final hasUploadedUrl =
          widget.authController.currentUser?.photoURL?.trim().isNotEmpty ==
          true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            hasUploadedUrl
                ? 'Profile photo updated.'
                : 'Photo set locally. It will upload once Firebase Storage is enabled.',
          ),
        ),
      );
    } on AuthFlowException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _MailboxButton extends StatefulWidget {
  const _MailboxButton({required this.uid, required this.onPressed});

  final String uid;
  final VoidCallback onPressed;

  @override
  State<_MailboxButton> createState() => _MailboxButtonState();
}

class _MailboxButtonState extends State<_MailboxButton> {
  late Stream<int> _notificationsCountStream;
  late Stream<int> _requestsCountStream;

  @override
  void initState() {
    super.initState();
    _configureStreams();
  }

  @override
  void didUpdateWidget(covariant _MailboxButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.uid != oldWidget.uid) {
      _configureStreams();
    }
  }

  void _configureStreams() {
    _notificationsCountStream = NotificationsRepository(
      uid: widget.uid,
    ).watchUnreadCount();
    _requestsCountStream = HumanFriendsRepository(
      uid: widget.uid,
    ).watchUnreadRequestCount();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: _notificationsCountStream,
      initialData: 0,
      builder: (context, notificationsSnapshot) {
        return StreamBuilder<int>(
          stream: _requestsCountStream,
          initialData: 0,
          builder: (context, requestsSnapshot) {
            final unreadCount =
                (notificationsSnapshot.data ?? 0) +
                (requestsSnapshot.data ?? 0);
            final unreadLabel = unreadCount > 99 ? '99+' : '$unreadCount';
            return IconButton(
              padding: const EdgeInsets.only(right: 6),
              tooltip: unreadCount == 0
                  ? 'Notifications'
                  : '$unreadCount unread notifications',
              onPressed: widget.onPressed,
              icon: SizedBox.square(
                dimension: 32,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    const Icon(Icons.mail_outline),
                    if (unreadCount > 0)
                      Positioned(
                        right: -7,
                        top: -6,
                        child: Text(
                          unreadLabel,
                          style: const TextStyle(
                            color: Color(0xFFC34A3F),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ProfileIdentityHeader extends StatefulWidget {
  const _ProfileIdentityHeader({
    super.key,
    required this.displayName,
    required this.accountHint,
    required this.photoUrl,
    required this.localPhotoPath,
    required this.initialBio,
    this.hasEditedBio = false,
    required this.isAvatarBusy,
    required this.onPickPhoto,
    this.onSaveBio,
  });

  final String displayName;
  final String accountHint;
  final String? photoUrl;
  final String? localPhotoPath;
  final String initialBio;
  final bool hasEditedBio;
  final bool isAvatarBusy;
  final VoidCallback? onPickPhoto;
  final Future<void> Function(String bio)? onSaveBio;

  @override
  State<_ProfileIdentityHeader> createState() => _ProfileIdentityHeaderState();
}

class _ProfileIdentityHeaderState extends State<_ProfileIdentityHeader> {
  late final TextEditingController _bioController;
  late final FocusNode _bioFocusNode;
  late String _savedBio;
  bool _isSaving = false;
  bool _hasPendingBioEdit = false;
  late bool _hasEditedBio;

  @override
  void initState() {
    super.initState();
    _savedBio = widget.initialBio;
    _hasEditedBio = widget.hasEditedBio;
    _bioController = TextEditingController(text: widget.initialBio)
      ..addListener(_handleBioChanged);
    _bioFocusNode = FocusNode()..addListener(_handleBioFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _ProfileIdentityHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasEditedBio != oldWidget.hasEditedBio && widget.hasEditedBio) {
      _hasEditedBio = true;
    }
    if (widget.initialBio != oldWidget.initialBio && !_bioFocusNode.hasFocus) {
      _savedBio = widget.initialBio;
      _bioController.value = TextEditingValue(
        text: widget.initialBio,
        selection: TextSelection.collapsed(offset: widget.initialBio.length),
      );
    }
  }

  @override
  void dispose() {
    _bioController
      ..removeListener(_handleBioChanged)
      ..dispose();
    _bioFocusNode
      ..removeListener(_handleBioFocusChanged)
      ..dispose();
    super.dispose();
  }

  void _handleBioChanged() {
    final hasPendingEdit = _bioController.text.trim() != _savedBio;
    if (mounted && hasPendingEdit != _hasPendingBioEdit) {
      setState(() => _hasPendingBioEdit = hasPendingEdit);
    }
  }

  void _handleBioFocusChanged() {
    if (!_bioFocusNode.hasFocus) {
      unawaited(_saveBio());
    }
  }

  Future<void> _saveBio() async {
    final onSave = widget.onSaveBio;
    final bio = _bioController.text.trim();
    if (onSave == null || _isSaving || bio == _savedBio) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      await onSave(bio);
      if (!mounted) {
        return;
      }
      _savedBio = bio;
      _hasPendingBioEdit = false;
      _hasEditedBio = true;
      if (_bioController.text != bio) {
        _bioController.value = TextEditingValue(
          text: bio,
          selection: TextSelection.collapsed(offset: bio.length),
        );
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Bio saved.')));
    } on AuthFlowException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save your bio.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProfileAvatar(
          displayName: widget.displayName,
          photoUrl: widget.photoUrl,
          localPhotoPath: widget.localPhotoPath,
          radius: 46,
          showEditBadge: widget.onPickPhoto != null,
          onTap: widget.isAvatarBusy ? null : widget.onPickPhoto,
          heroTag: 'profile-avatar-me',
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.headlineMedium?.copyWith(fontSize: 24),
              ),
              const SizedBox(height: 4),
              Text(
                widget.accountHint,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _bioController,
                focusNode: _bioFocusNode,
                enabled: widget.onSaveBio != null,
                readOnly: _isSaving,
                minLines: 2,
                maxLines: 3,
                maxLength: AppAuthController.maxProfileBioLength,
                buildCounter:
                    (
                      context, {
                      required currentLength,
                      required isFocused,
                      required maxLength,
                    }) {
                      if (!isFocused) {
                        return null;
                      }
                      return Text(
                        '$currentLength/$maxLength',
                        style: Theme.of(context).textTheme.bodySmall,
                      );
                    },
                decoration: InputDecoration(
                  labelText: _hasEditedBio ? null : 'Bio',
                  hintText: 'Tell people a little about yourself',
                  alignLabelWithHint: true,
                  border: InputBorder.none,
                  suffixIcon: _isSaving
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : _hasPendingBioEdit
                      ? IconButton(
                          tooltip: 'Save bio',
                          onPressed: widget.onSaveBio == null ? null : _saveBio,
                          icon: const Icon(Icons.check_rounded),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileSettingsScreen extends StatelessWidget {
  const _ProfileSettingsScreen({
    required this.settingsController,
    required this.musicController,
    required this.authController,
  });

  final AppSettingsController settingsController;
  final BackgroundMusicController musicController;
  final AppAuthController authController;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        settingsController,
        musicController,
        authController,
      ]),
      builder: (context, _) {
        final selectedTextSize = settingsController.readingComfort;
        final musicVolume = settingsController.musicVolume;
        final cameraRotateSensitivity =
            settingsController.cameraRotateSensitivity;
        final musicStatus = musicVolume <= 0
            ? 'Music is muted'
            : musicController.statusMessage.startsWith('Playing ')
            ? switch (musicController.source) {
                MusicSource.builtIn => 'Playing the Freewind playlist',
                MusicSource.appleMusic => 'Playing your Apple Music playlist',
              }
            : musicController.statusMessage;
        final trimmedName = authController.currentUser?.displayName?.trim();
        final displayName = (trimmedName?.isNotEmpty ?? false)
            ? trimmedName
            : null;

        return Scaffold(
          backgroundColor: AppColors.cream,
          appBar: AppBar(
            backgroundColor: AppColors.cream.withValues(alpha: 0.94),
            foregroundColor: AppColors.ink,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: Text(
              'Settings',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            leading: BackButton(
              onPressed: () => Navigator.of(context).pop(),
              style: ButtonStyle(
                iconSize: selectedTextSize == ReadingComfort.small
                    ? WidgetStateProperty.all(20)
                    : selectedTextSize == ReadingComfort.medium
                    ? WidgetStateProperty.all(24)
                    : WidgetStateProperty.all(28),
              ),
            ),
          ),
          body: Stack(
            children: [
              const AmbientBackground(showSideGlow: true),
              SafeArea(
                top: false,
                child: AppPage(
                  title: '',
                  subtitle: '',
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
                  children: [
                    const SectionHeader(
                      title: 'Your profile',
                      subtitle: 'How you appear to other people.',
                    ),
                    const SizedBox(height: 14),
                    _SettingsAction(
                      icon: Icons.badge_outlined,
                      title: 'Display name',
                      detail: displayName ?? 'Not set yet. Tap to add one.',
                      onTap: () => showDisplayNamePrompt(
                        context,
                        authController: authController,
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SectionHeader(
                      title: 'Public profile visibility',
                      subtitle: 'Choose what other people can see.',
                    ),
                    const SizedBox(height: 12),
                    SoftCard(
                      child: Column(
                        children: [
                          _SettingsSwitchRow(
                            title: 'Mood record',
                            detail: 'Show the weekly mood chart publicly.',
                            value: settingsController.showHappinessIndex,
                            onChanged: (value) {
                              settingsController.setPublicProfileVisibility(
                                showHappinessIndex: value,
                              );
                              _syncVisibility(context);
                            },
                          ),
                          const Divider(),
                          _SettingsSwitchRow(
                            title: 'Likes',
                            detail: 'Show the likes stat pill publicly.',
                            value: settingsController.showLikesStat,
                            onChanged: (value) {
                              settingsController.setPublicProfileVisibility(
                                showLikesStat: value,
                              );
                              _syncVisibility(context);
                            },
                          ),
                          const Divider(),
                          _SettingsSwitchRow(
                            title: 'Friends',
                            detail: 'Show the friends stat pill publicly.',
                            value: settingsController.showFriendsStat,
                            onChanged: (value) {
                              settingsController.setPublicProfileVisibility(
                                showFriendsStat: value,
                              );
                              _syncVisibility(context);
                            },
                          ),
                          const Divider(),
                          _SettingsSwitchRow(
                            title: 'Active streak',
                            detail: 'Show the active-days stat publicly.',
                            value: settingsController.showActiveStat,
                            onChanged: (value) {
                              settingsController.setPublicProfileVisibility(
                                showActiveStat: value,
                              );
                              _syncVisibility(context);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SectionHeader(
                      title: 'Weather',
                      subtitle:
                          'Scenery, weather and time of day shown through the room window.',
                    ),
                    const SizedBox(height: 12),
                    SoftCard(
                      child: WeatherSettingsControls(
                        skyWeather: settingsController.skyWeather,
                        weatherAuto: settingsController.weatherAuto,
                        skyTimeOfDay: settingsController.skyTimeOfDay,
                        onSkyWeather: settingsController.setSkyWeather,
                        onWeatherAuto: settingsController.setWeatherAuto,
                        onSkyTimeOfDay: settingsController.setSkyTimeOfDay,
                        outdoorEnvironment:
                            settingsController.outdoorEnvironment,
                        onOutdoorEnvironment:
                            settingsController.setOutdoorEnvironment,
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SectionHeader(title: 'Reading comfort'),
                    const SizedBox(height: 12),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final option in ReadingComfort.values)
                                ChoiceChip(
                                  label: Text(option.label),
                                  selected: selectedTextSize == option,
                                  onSelected: (_) {
                                    settingsController.setReadingComfort(
                                      option,
                                    );
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Applies across the app and stays saved for next time.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SectionHeader(title: 'Audio settings'),
                    const SizedBox(height: 12),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.music_note_rounded,
                                color: AppColors.clay,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Background music',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${(musicVolume * 100).round()}%',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ],
                          ),
                          Slider(
                            value: musicVolume,
                            onChanged: settingsController.setMusicVolume,
                          ),
                          Text(
                            musicStatus,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SectionHeader(
                      title: 'Camera',
                      subtitle:
                          'How fast the room turns when you drag to look around.',
                    ),
                    const SizedBox(height: 12),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.threesixty_rounded,
                                color: AppColors.clay,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Rotate sensitivity',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${cameraRotateSensitivity.toStringAsFixed(1)}x',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ],
                          ),
                          Slider(
                            value: cameraRotateSensitivity,
                            min: AppSettingsController
                                .minCameraRotateSensitivity,
                            max: AppSettingsController
                                .maxCameraRotateSensitivity,
                            divisions: 14,
                            label:
                                '${cameraRotateSensitivity.toStringAsFixed(1)}x',
                            onChanged:
                                settingsController.setCameraRotateSensitivity,
                          ),
                          Text(
                            'Applies to the room view and stays saved for next time.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    const SectionHeader(
                      title: 'Account actions',
                      subtitle:
                          'Keep sensitive actions separated from everyday controls.',
                    ),
                    const SizedBox(height: 14),
                    _SettingsAction(
                      icon: Icons.logout_rounded,
                      title: 'Log out',
                      detail: 'Sign out from this device.',
                      onTap: () => _confirmSignOut(context),
                    ),
                    const SizedBox(height: 12),
                    _SettingsAction(
                      icon: Icons.delete_outline_rounded,
                      title: 'Delete account',
                      detail:
                          'Permanently remove profile data and room progress.',
                      destructive: true,
                      onTap: () => _confirmDeleteAccount(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _syncVisibility(BuildContext context) {
    unawaited(
      authController
          .updatePublicProfileVisibility(
            showHappinessIndex: settingsController.showHappinessIndex,
            showLikesStat: settingsController.showLikesStat,
            showFriendsStat: settingsController.showFriendsStat,
            showActiveStat: settingsController.showActiveStat,
          )
          .catchError((Object _) {
            if (!context.mounted) {
              return;
            }
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not sync public profile visibility.'),
              ),
            );
          }),
    );
  }

  Future<void> _confirmDeleteAccount(BuildContext context) async {
    final didConfirm = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (didConfirm != true || !context.mounted) {
      return;
    }

    final navigator = Navigator.of(context);
    // showDialog uses the root navigator, which may differ from the one
    // Settings was pushed on.
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Expanded(child: Text('Deleting your account…')),
          ],
        ),
      ),
    );
    try {
      await authController.deleteAccount(
        beforeSignOut: () {
          rootNavigator.popUntil((route) => route.isFirst);
          if (navigator != rootNavigator && navigator.mounted) {
            navigator.popUntil((route) => route.isFirst);
          }
        },
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Your account has been deleted.')),
      );
    } on AuthFlowException catch (error) {
      rootNavigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final didConfirm = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SoftCard(
              color: Colors.white.withValues(alpha: 0.94),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Log out now?',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'The next app open will show the login screen again until you sign back in.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Stay signed in'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          child: const Text('Log out'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (didConfirm != true || !context.mounted) {
      return;
    }

    try {
      await authController.signOut();
      if (context.mounted) {
        Navigator.of(context).pop();
      }
    } on AuthFlowException catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _ProfileStatsRow extends StatelessWidget {
  const _ProfileStatsRow({
    required this.uid,
    required this.showLikes,
    required this.showFriends,
    required this.showActive,
    this.tint = AppColors.blush,
  });

  final String? uid;
  final bool showLikes;
  final bool showFriends;
  final bool showActive;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final uid = this.uid;
    final stats = uid == null ? null : ProfileStats(uid);

    final pills = <Widget>[
      if (showLikes)
        _StatPill(
          icon: Icons.favorite_rounded,
          label: 'Likes',
          stream: stats?.likesReceived(),
          format: (value) => '$value',
          tint: tint,
        ),
      if (showFriends)
        _StatPill(
          icon: Icons.person_rounded,
          label: 'Friends',
          stream: stats?.friendsCount(),
          format: (value) => '$value',
          tint: tint,
        ),
      if (showActive)
        _StatPill(
          icon: Icons.local_fire_department_rounded,
          label: 'Active',
          stream: stats?.activeDays(),
          format: (value) => value == 1 ? '1 day' : '$value days',
          tint: tint,
        ),
    ];

    if (pills.isEmpty) {
      return const SizedBox.shrink();
    }

    return Row(
      children: [
        for (var index = 0; index < pills.length; index++) ...[
          if (index > 0) const SizedBox(width: 10),
          Expanded(child: pills[index]),
        ],
      ],
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.icon,
    required this.label,
    required this.stream,
    required this.format,
    required this.tint,
  });

  final IconData icon;
  final String label;
  final Stream<int>? stream;
  final String Function(int) format;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final stream = this.stream;
    if (stream == null) {
      return InfoPill(icon: icon, label: label, value: '—', tint: tint);
    }

    return StreamBuilder<int>(
      stream: stream,
      builder: (context, snapshot) {
        final String value;
        if (snapshot.hasData) {
          value = format(snapshot.data!);
        } else if (snapshot.hasError) {
          value = '—';
        } else {
          value = '…';
        }
        return InfoPill(icon: icon, label: label, value: value, tint: tint);
      },
    );
  }
}

class _HappinessIndexCard extends StatelessWidget {
  const _HappinessIndexCard({
    required this.isInteractive,
    required this.uid,
    this.onTap,
  });

  final bool isInteractive;
  final String? uid;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final uid = this.uid;
    if (uid == null) {
      return _wrap(
        _card(
          context,
          WeeklyMoodSummary.fromEntries(const {}, today: DateTime.now()),
        ),
      );
    }

    return StreamBuilder<Map<String, MoodEntry>>(
      stream: MoodRepository(uid).watchRecent(),
      builder: (context, snapshot) {
        final summary = WeeklyMoodSummary.fromEntries(
          snapshot.data ?? const {},
          today: DateTime.now(),
        );
        return _wrap(_card(context, summary));
      },
    );
  }

  Widget _wrap(Widget card) =>
      isInteractive ? GestureDetector(onTap: onTap, child: card) : card;

  Widget _card(BuildContext context, WeeklyMoodSummary summary) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isInteractive
                      ? 'Tap to open monthly mood calendar'
                      : 'Weekly Mood record',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: 8),
              if (isInteractive)
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 16,
                  color: AppColors.clay,
                ),
            ],
          ),
          const SizedBox(height: 14),
          MoodBarChart(
            values: summary.values,
            labels: summary.labels,
            emoji: summary.emoji,
          ),
          const SizedBox(height: 18),
          Text(
            summary.hasData
                ? 'Average happiness level: ${summary.averagePercent}%'
                : 'No mood check-ins yet this week',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  const _SettingsSwitchRow({
    required this.title,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(detail, style: Theme.of(context).textTheme.bodyMedium),
        value: value,
        onChanged: onChanged,
        activeThumbColor: AppColors.clay,
      ),
    );
  }
}

class _SettingsAction extends StatelessWidget {
  const _SettingsAction({
    required this.icon,
    required this.title,
    required this.detail,
    this.destructive = false,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool destructive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: SoftCard(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                height: 46,
                width: 46,
                decoration: BoxDecoration(
                  color: destructive
                      ? const Color(0xFFF7DEDA)
                      : AppColors.blush.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: destructive ? const Color(0xFFC34A3F) : AppColors.clay,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: destructive ? const Color(0xFFC34A3F) : null,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(detail, style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final TextEditingController _confirm = TextEditingController();

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready => _confirm.text.trim().toUpperCase() == 'DELETE';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete your account?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This permanently deletes your profile, room and furniture, '
            'mood journal, AI companions and chats, messages, and Hall '
            'posts and comments. This cannot be undone.',
          ),
          const SizedBox(height: 16),
          const Text('Type DELETE to confirm.'),
          const SizedBox(height: 8),
          TextField(
            controller: _confirm,
            autofocus: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
          ),
          onPressed: _ready ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Delete forever'),
        ),
      ],
    );
  }
}
