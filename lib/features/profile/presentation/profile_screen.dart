import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/data/auth_service.dart';

/// Profile data snapshot sourced strictly from Firebase Auth (never invented).
class ProfileUserSummary {
  const ProfileUserSummary({
    this.displayName,
    this.email,
    required this.uid,
    required this.providerLabel,
    required this.emailVerified,
  });

  final String? displayName;
  final String? email;
  final String uid;
  final String providerLabel;
  final bool emailVerified;

  factory ProfileUserSummary.fromFirebaseUser(User? user) {
    if (user == null) {
      return const ProfileUserSummary(
        uid: 'Unavailable',
        providerLabel: 'Not signed in',
        emailVerified: false,
      );
    }

    final providers = user.providerData.map((p) => p.providerId).toSet();
    final providerLabel = providers.contains('google.com')
        ? 'Google Sign-In'
        : providers.contains('password')
            ? 'Email & Password'
            : 'Firebase Auth';

    final trimmedName = user.displayName?.trim();
    return ProfileUserSummary(
      displayName:
          (trimmedName != null && trimmedName.isNotEmpty) ? trimmedName : null,
      email: user.email,
      uid: user.uid,
      providerLabel: providerLabel,
      emailVerified: user.emailVerified,
    );
  }
}

/// Account, privacy, and app-metadata screen.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    this.userSummaryOverride,
    this.onSignOutOverride,
  });

  final ProfileUserSummary? userSummaryOverride;
  final Future<void> Function()? onSignOutOverride;

  @override
  Widget build(BuildContext context) {
    final summary = userSummaryOverride ??
        ProfileUserSummary.fromFirebaseUser(FirebaseAuth.instance.currentUser);
    final initialsSource =
        summary.displayName ?? summary.email ?? 'B';
    final initial = initialsSource.trim().isNotEmpty
        ? initialsSource.trim()[0].toUpperCase()
        : 'B';

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                _card(
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: AppColors.primaryTealSoft,
                        child: Text(
                          initial,
                          style: AppTextStyles.pageTitle.copyWith(
                            color: AppColors.primaryTeal,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (summary.displayName != null) ...[
                              Text(
                                summary.displayName!,
                                style: AppTextStyles.sectionTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                            ],
                            Text(
                              summary.email ?? 'No email available',
                              style: summary.displayName != null
                                  ? AppTextStyles.bodyMuted
                                  : AppTextStyles.cardTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                StatusBadge(
                                  label: summary.providerLabel,
                                  tone: StatusBadgeTone.info,
                                  icon: Icons.verified_user_outlined,
                                ),
                                StatusBadge(
                                  label: summary.emailVerified
                                      ? 'Email verified'
                                      : 'Email unverified',
                                  tone: summary.emailVerified
                                      ? StatusBadgeTone.positive
                                      : StatusBadgeTone.neutral,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                const SectionHeader(title: 'Account & Storage'),
                const SizedBox(height: 10),
                _card(
                  child: Column(
                    children: [
                      _detailTile(
                        icon: Icons.badge_outlined,
                        title: 'Account ID',
                        subtitle: _maskUid(summary.uid),
                      ),
                      const Divider(),
                      _detailTile(
                        icon: Icons.smartphone_outlined,
                        title: 'Original Report Images',
                        subtitle:
                            'Stored persistently in app-private storage on this device only.',
                      ),
                      const Divider(),
                      _detailTile(
                        icon: Icons.cloud_done_outlined,
                        title: 'Structured Results & Report Insights',
                        subtitle:
                            'Saved privately to your authenticated Cloud Firestore account.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                const SectionHeader(title: 'Privacy & Medical Notice'),
                const SizedBox(height: 10),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _detailTile(
                        icon: Icons.lock_outline_rounded,
                        title: 'Explicit Analysis Consent & App Check',
                        subtitle:
                            'Report images are processed by BloodSenz cloud analysis only after you approve transmission, protected by Firebase Auth and App Check.',
                      ),
                      const Divider(),
                      _detailTile(
                        icon: Icons.medical_information_outlined,
                        title: 'Informational Only',
                        subtitle:
                            'BloodSenz does not diagnose conditions or recommend treatment. Always verify figures against the original report and consult a clinician.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _card(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('App version', style: AppTextStyles.label),
                      Text(
                        AppTheme.appVersion,
                        style: AppTextStyles.bodyMuted,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SecondaryButton(
                  label: 'Sign out',
                  icon: Icons.logout_rounded,
                  isDestructive: true,
                  onPressed: () => _confirmSignOut(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out of BloodSenz?'),
        content: const Text(
          'Your locally stored report images remain on this device, and your Firestore history stays linked to your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (onSignOutOverride != null) {
      await onSignOutOverride!();
    } else {
      await AuthService().signOut();
    }
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }

  Widget _detailTile({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.primaryTeal),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.label),
                const SizedBox(height: 3),
                Text(subtitle, style: AppTextStyles.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _maskUid(String uid) {
    if (uid.length <= 10) return uid;
    return '${uid.substring(0, 6)}…${uid.substring(uid.length - 4)}';
  }
}
