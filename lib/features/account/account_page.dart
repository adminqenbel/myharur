import 'package:flutter/material.dart';
import '../../core/services/feature_flag_service.dart';
import '../local_hub/local_activity.dart';
import '../local_hub/local_data.dart';
import '../local_hub/local_inbox.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/models/place.dart';
import '../../core/models/user_profile.dart';
import '../../core/services/account_store.dart';
import '../../core/services/auth_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/ui_runtime_scope.dart';
import '../admin/admin_panel_page.dart';
import '../common/language_switch.dart';
import '../help/help_page.dart';
import '../support/support_bot_page.dart';
import '../update/in_app_update_sheet.dart';
import '../map/address_picker.dart';
import '../security/mfa_pages.dart';
import '../security/phone_signin_sheet.dart';
import 'bug_report_sheet.dart';
import 'my_posts_page.dart';
import 'notifications_page.dart';
import 'switch_account_sheet.dart';
import 'privacy_page.dart';
import '../runtime/runtime_features.dart';

// ==============================================================================
// ACCOUNT: Google profile, security by QenShar, profile details, language, sign-in options,
// help. Staff tools live here too (admin panel); the Review queue is its own tab.
// ==============================================================================
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Future<void> _refresh() async {
    await AuthService.refreshProfile();
    await AuthService.refreshMfa();
  }

  // ── actions ────────────────────────────────────────────────────────────────

  Future<void> _signOut() async {
    final t = context.t;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.signOut),
        content: Text(t.signOutConfirm),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.signOut, style: const TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok == true) await AuthService.signOut();
  }

  Future<void> _deleteAccount() async {
    final t = context.t;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final deadline = await AuthService.deletionDeadline();
      if (!mounted) return;
      if (deadline != null) {
        final date = MaterialLocalizations.of(context).formatFullDate(deadline);
        final cancel = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(t.deletionScheduled(date)),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(t.closeAction)),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(t.keepAccount)),
            ],
          ),
        );
        if (cancel == true) {
          final kept = await AuthService.cancelDeletion();
          messenger.showSnackBar(
              SnackBar(content: Text(kept ? t.accountKept : t.deleteFailed)));
        }
        return;
      }
      final days = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.deleteTitle),
        content: Text(t.deleteBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.cancel)),
            for (final days in [14, 30])
              TextButton(onPressed: () => Navigator.pop(ctx, days), child: Text(t.deleteAfterDays(days))),
        ],
      ),
    );
    if (days == null) return;
      await AuthService.requestDeletion(days);
      messenger.showSnackBar(SnackBar(content: Text(t.deletionRequested)));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(t.deleteFailed)));
    }
  }

  Future<void> _editAddress() async {
    final picked = await pickLocation(context, initial: AuthService.currentProfile.address);
    if (picked == null) return; // cancelled
    final ok = await AuthService.saveProfile(address: picked, clearAddress: picked.isEmpty);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? context.t.profileUpdated : context.t.saveFailed)));
  }

  void _editProfile() => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const _EditProfileSheet());

  void _setPassword() => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const _PasswordSheet());

  // ── build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AuthNotifier.instance, AuthService.mfa]),
      builder: (context, _) {
        final t = context.t;
        final ui = UiRuntimeScope.screen(context, 'account');
        final p = AuthService.currentProfile;
        final email = p.email.isNotEmpty
            ? p.email
            : (AuthService.currentUser?.email ?? '');
        final google = AuthService.hasGoogleIdentity;
        final mfa = AuthService.mfa.value;
        final mfaOn =
            mfa == MfaStatus.satisfied || mfa == MfaStatus.needsChallenge;

        String value(String v) => v.isEmpty ? t.notSet : v;

        return CustomScrollView(
          slivers: [
            LargeTitleSliver(title: ui.label(context, 'title', t.accountTitle)),
            refreshSliver(_refresh),
            const SliverToBoxAdapter(child: RuntimeSlot('account_top')),
            const SliverToBoxAdapter(child: RuntimeFeatureLinks()),
            SliverToBoxAdapter(
                child: RuntimeScreenBlocks(config: ui, children: {
              'identity': Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter, 4, AppSpacing.gutter, 14),
                child: AppCard(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Avatar(
                          url: AuthService.avatarUrl,
                          name: p.fullName,
                          size: 68),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.fullName,
                                style: AppTextStyles.title3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            if (email.isNotEmpty)
                              Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(email,
                                      style: AppTextStyles.footnote,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis)),
                            const SizedBox(height: 8),
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              Tag(
                                  label: _roleName(t, p),
                                  color: p.isSuperAdmin
                                      ? AppColors.weatherRed
                                      : (p.isStaff
                                          ? AppColors.govt
                                          : AppColors.primary),
                                  icon:
                                      p.isStaff ? Icons.shield_rounded : null),
                              Tag(
                                  label: google ? 'Google' : 'Email',
                                  color: context.appColors.tertiaryLabel,
                                  icon: google
                                      ? Icons.verified_user_rounded
                                      : Icons.mail_rounded),
                            ]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              'privacy': Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter, 0, AppSpacing.gutter, 22),
                child: AppCard(
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const PrivacyPage())),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 64,
                        height: 52,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                            color: Theme.of(context).scaffoldBackgroundColor, shape: squircle(14)),
                        child: Image.asset('assets/brand/qenshar.png',
                            height: 40,
                            fit: BoxFit.contain,
                            semanticLabel: 'QenShar'),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.qenSharTitle, style: AppTextStyles.headline),
                            Text(t.qenSharSub, style: AppTextStyles.footnote),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          color: context.appColors.quaternaryLabel),
                    ],
                  ),
                ),
              ),
              if (p.isAdmin)
                'staff': GroupedSection(
                  margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                  header: t.staffTools,
                  dividerIndent: 58,
                  children: [
                    GroupedRow(
                      icon: Icons.admin_panel_settings_rounded,
                      iconColor: AppColors.govt,
                      title: t.adminPanel,
                      chevron: true,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const AdminPanelPage())),
                    ),
                  ],
                ),
              'profile': GroupedSection(
                margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                header: ui.label(context, 'profile_title', t.profileSection),
                children: [
                  GroupedRow(
                      title: t.username,
                      value: p.username.startsWith('@')
                          ? p.username
                          : '@${p.username}'),
                  GroupedRow(title: t.memberId, value: p.mmid),
                  GroupedRow(title: t.phone, value: value(p.phone)),
                  GroupedRow(title: t.bloodGroup, value: value(p.bloodGroup)),
                  GroupedRow(
                      title: t.address,
                      value: p.address == null ? t.notSet : p.address!.label,
                      chevron: true,
                      onTap: _editAddress),
                  GroupedRow(
                    title: t.emergencyContact,
                    value: p.emergencyContactName.isEmpty &&
                            p.emergencyContactPhone.isEmpty
                        ? t.notSet
                        : [p.emergencyContactName, p.emergencyContactPhone]
                            .where((s) => s.isNotEmpty)
                            .join(' · '),
                  ),
                  GroupedRow(
                      title: t.editProfile,
                      titleColor: AppColors.primary,
                      onTap: _editProfile),
                ],
              ),
              'preferences': GroupedSection(
                margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                header: ui.label(context, 'preferences_title', t.preferences),
                children: [
                  GroupedRow(
                      title: t.language,
                      trailing: const LanguageSwitch(width: 168)),
                  const _AppearanceRow(),
                ],
              ),
              'signin': GroupedSection(
                margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                header: ui.label(context, 'signin_title', t.signInSection),
                dividerIndent: 58,
                children: [
                  GroupedRow(
                    icon: Icons.key_rounded,
                    iconColor: context.appColors.tertiaryLabel,
                    title: t.passwordForUsername,
                    subtitle: t.passwordForUsernameSub,
                    value: AuthService.hasPasswordLogin ? '✓' : null,
                    chevron: true,
                    onTap: _setPassword,
                  ),
                  GroupedRow(
                    icon: Icons.sms_outlined,
                    iconColor: p.phoneVerified
                        ? AppColors.success
                        : context.appColors.tertiaryLabel,
                    title: t.addPhoneSignIn,
                    subtitle: t.addPhoneSignInSub,
                    value: p.phoneVerified ? '✓' : null,
                    chevron: !p.phoneVerified,
                    onTap: p.phoneVerified
                        ? null
                        : () => showPhoneSignInSheet(context),
                  ),
                  GroupedRow(
                    icon: Icons.shield_rounded,
                    iconColor: mfaOn
                        ? AppColors.success
                        : (p.requiresMfa
                            ? AppColors.danger
                            : context.appColors.tertiaryLabel),
                    title: t.mfaTitle,
                    subtitle: p.requiresMfa ? t.mfaRequired : null,
                    value: mfaOn ? t.mfaEnabled : t.notSet,
                    chevron: !mfaOn,
                    onTap: mfaOn
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => const MfaEnrollPage())),
                  ),
                ],
              ),
              'safety': GroupedSection(
                margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                header: ui.label(context, 'safety_title', t.safetySection),
                dividerIndent: 58,
                children: [
                  GroupedRow(
                    icon: Icons.notifications_rounded,
                    iconColor: AppColors.danger,
                    title: t.notifications,
                    subtitle: t.notificationsSub,
                    chevron: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const NotificationsPage())),
                  ),
                  if (FeatureFlagService.isEnabled('local_hub')) ...[
                    GroupedRow(
                      icon: Icons.inbox_outlined,
                      title: lt(context, 'Notification inbox', 'அறிவிப்புப் பெட்டி'),
                      chevron: true,
                      onTap: () => localOpen(context, const LocalInboxPage()),
                    ),
                    GroupedRow(
                      icon: Icons.work_outline,
                      title: lt(context, 'My applications', 'என் விண்ணப்பங்கள்'),
                      chevron: true,
                      onTap: () => localOpen(context, const LocalMyActivityPage(jobs: true)),
                    ),
                    GroupedRow(
                      icon: Icons.event_outlined,
                      title: lt(context, 'My events', 'என் நிகழ்வுகள்'),
                      chevron: true,
                      onTap: () => localOpen(context, const LocalMyActivityPage(jobs: false)),
                    ),
                    GroupedRow(
                      icon: Icons.manage_accounts_outlined,
                      title: lt(context, 'Recruitment', 'பணியாளர் ஆட்சேர்ப்பு'),
                      chevron: true,
                      onTap: () => localOpen(context, const LocalRecruitmentPage()),
                    ),
                  ],
                  GroupedRow(
                    icon: Icons.edit_note_rounded,
                    iconColor: AppColors.primary,
                    title: t.myPosts,
                    subtitle: t.myPostsSub,
                    chevron: true,
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const MyPostsPage())),
                  ),
                  GroupedRow(
                    icon: Icons.block_rounded,
                    iconColor: context.appColors.tertiaryLabel,
                    title: t.blockedAuthors,
                    subtitle: t.blockedAuthorsSub,
                    chevron: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const BlockedAuthorsPage())),
                  ),
                  GroupedRow(
                    icon: Icons.bug_report_outlined,
                    iconColor: AppColors.road,
                    title: t.reportBug,
                    subtitle: t.reportBugSub,
                    chevron: true,
                    onTap: () => showBugReportSheet(context),
                  ),
                ],
              ),
              'support': GroupedSection(
                header: ui.label(context, 'support_title', '').isEmpty
                    ? null
                    : ui.label(context, 'support_title', ''),
                margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                dividerIndent: 58,
                children: [
                  GroupedRow(
                    icon: Icons.support_agent_rounded,
                    iconColor: AppColors.success,
                    title: t.supportChat,
                    subtitle: t.supportChatSub,
                    chevron: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const SupportBotPage())),
                  ),
                  GroupedRow(
                    icon: Icons.help_outline_rounded,
                    iconColor: AppColors.primary,
                    title: t.helpAndSupport,
                    chevron: true,
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const HelpPage())),
                  ),
                ],
              ),
              if (AccountStore.supported)
                'switcher': GroupedSection(
                  margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                  dividerIndent: 58,
                  children: [
                    GroupedRow(
                      icon: Icons.swap_horiz_rounded,
                      iconColor: AppColors.primary,
                      title: t.switchAccount,
                      subtitle: t.switchAccountSub,
                      chevron: true,
                      onTap: () => showSwitchAccountSheet(context),
                    ),
                  ],
                ),
              'session': GroupedSection(
                margin: EdgeInsets.fromLTRB(16, 0, 16, ui.compact ? 8 : 22),
                children: [
                  GroupedRow(
                      title: t.signOut,
                      titleColor: AppColors.danger,
                      onTap: _signOut),
                  GroupedRow(
                      title: t.deleteAccount,
                      titleColor: AppColors.danger,
                      onTap: _deleteAccount),
                ],
              ),
              'footer': Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 34),
                child: Column(children: [
                  TextButton.icon(
                    icon: const Icon(Icons.system_update_rounded),
                    label: Text(t.updateCheck),
                    onPressed: () => checkForAppUpdate(context),
                  ),
                  const Opacity(opacity: 0.9, child: BrandLogo(width: 64)),
                  const SizedBox(height: 8),
                  Text(t.appVersion, style: AppTextStyles.caption2),
                ]),
              ),
              'notice': Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: RuntimeScreenNotice(config: ui)),
            })),
            const SliverToBoxAdapter(child: RuntimeSlot('account_bottom')),
            const SliverBottomInset(),
          ],
        );
      },
    );
  }

  static String _roleName(AppLocalizations t, UserProfile p) {
    if (p.isSuperAdmin) return t.roleSuperadmin;
    if (p.isAdmin) return t.roleAdmin;
    if (p.isModerator) return t.roleModerator;
    if (p.isGovtOfficial) return t.roleGovt;
    return t.roleResident;
  }
}

class _AppearanceRow extends StatelessWidget {
  const _AppearanceRow();

  String _label(BuildContext context, ThemeMode mode) => switch (mode) {
        ThemeMode.system => lt(context, 'System', 'சாதன அமைப்பு'),
        ThemeMode.light => lt(context, 'Light', 'வெளிர்'),
        ThemeMode.dark => lt(context, 'Dark', 'இருள்'),
      };

  @override
  Widget build(BuildContext context) {
    final controller = ThemeController.instance;
    final title = lt(context, 'Appearance', 'தோற்றம்');
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, current, _) => GroupedRow(
        title: title,
        value: _label(context, current),
        chevron: true,
        onTap: () async {
          final choice = await showModalBottomSheet<ThemeMode>(
            context: context,
            builder: (context) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final mode in ThemeMode.values)
                    ListTile(
                      title: Text(_label(context, mode)),
                      selected: mode == current,
                      trailing: mode == current ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(context, mode),
                    ),
                ],
              ),
            ),
          );
          if (choice != null) await controller.select(choice);
        },
      ),
    );
  }
}

// ── Edit profile ───────────────────────────────────────────────────────────────
class _EditProfileSheet extends StatefulWidget {
  const _EditProfileSheet();

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _ecName;
  late final TextEditingController _ecPhone;
  PickedLocation? _address;
  String? _blood;
  bool _saving = false;
  String? _error;

  static const _groups = ['A+', 'A-', 'B+', 'B-', 'O+', 'O-', 'AB+', 'AB-'];

  @override
  void initState() {
    super.initState();
    final p = AuthService.currentProfile;
    _name = TextEditingController(text: p.fullName);
    _phone = TextEditingController(text: p.phone);
    _ecName = TextEditingController(text: p.emergencyContactName);
    _ecPhone = TextEditingController(text: p.emergencyContactPhone);
    _address = p.address;
    _blood = p.bloodGroup.isEmpty ? null : p.bloodGroup;
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _ecName, _ecPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final t = context.t;
    if (_name.text.trim().length < 2) {
      setState(() => _error = t.nameRequired);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final ok = await AuthService.saveProfile(
      fullName: _name.text,
      phone: _phone.text,
      address: _address,
      clearAddress: _address == null,
      bloodGroup: _blood ?? '',
      emergencyContactName: _ecName.text,
      emergencyContactPhone: _ecPhone.text,
    );
    if (!mounted) return;
    if (ok) {
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(t.profileUpdated)));
    } else {
      setState(() {
        _saving = false;
        _error = t.saveFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t.editProfile, style: AppTextStyles.title2),
              const SizedBox(height: 16),
              TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: t.fullName)),
              const SizedBox(height: 10),
              TextField(controller: _phone, keyboardType: TextInputType.phone, maxLength: 20, decoration: InputDecoration(labelText: t.phone, counterText: '')),
              const SizedBox(height: 10),
              GroupedSection(
                margin: EdgeInsets.zero,
                children: [
                  GroupedRow(
                    title: t.addressOptional,
                    value: _address == null ? t.notSet : _address!.label,
                    chevron: true,
                    onTap: () async {
                      final picked = await pickLocation(context, initial: _address);
                      if (picked != null) setState(() => _address = picked.isEmpty ? null : picked);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(t.bloodGroup, style: AppTextStyles.footnote)),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final g in _groups) FilterPill(label: g, selected: _blood == g, onTap: () => setState(() => _blood = _blood == g ? null : g)),
              ]),
              const SizedBox(height: 18),
              TextField(controller: _ecName, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: t.emergencyContactName)),
              const SizedBox(height: 10),
              TextField(controller: _ecPhone, keyboardType: TextInputType.phone, maxLength: 20, decoration: InputDecoration(labelText: t.emergencyContactPhone, counterText: '')),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, textAlign: TextAlign.center, style: AppTextStyles.footnote.copyWith(color: AppColors.danger))),
              const SizedBox(height: 18),
              PrimaryButton(label: t.save, loading: _saving, onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Password for username sign-in ──────────────────────────────────────────────
class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet();

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _pw = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pw.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = context.t;
    final username = AuthService.currentProfile.username;
    if (!AuthService.isStrongPassword(_pw.text, username: username)) return setState(() => _error = t.passwordWeak);
    if (_pw.text != _confirm.text) return setState(() => _error = t.passwordMismatch);
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final ok = await AuthService.setPassword(_pw.text);
    if (!mounted) return;
    if (ok) {
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(t.passwordSaved(username.startsWith('@') ? username : '@$username'))));
    } else {
      setState(() {
        _saving = false;
        _error = t.passwordFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t.passwordForUsername, style: AppTextStyles.title2),
              const SizedBox(height: 6),
              Text(t.passwordForUsernameSub, style: AppTextStyles.subheadline.copyWith(color: context.appColors.secondaryLabel)),
              const SizedBox(height: 16),
              TextField(
                controller: _pw,
                obscureText: _obscure,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: t.newPassword,
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: context.appColors.tertiaryLabel),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(controller: _confirm, obscureText: _obscure, decoration: InputDecoration(labelText: t.confirmPassword)),
              Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text(t.passwordRules, style: AppTextStyles.caption1)),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, textAlign: TextAlign.center, style: AppTextStyles.footnote.copyWith(color: AppColors.danger))),
              const SizedBox(height: 18),
              PrimaryButton(label: t.save, loading: _saving, onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }
}
