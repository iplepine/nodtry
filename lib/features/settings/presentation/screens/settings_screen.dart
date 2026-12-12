import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings_state.dart';
import '../viewmodel/settings_viewmodel.dart';
import '../widgets/share_photo_consent_tile.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_theme_enum.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../routes/app_router.dart';
import '../../../../providers/repository_provider.dart';
import '../../../../utils/ui_error_codes.dart';
import '../../../../core/legal_links.dart';
import '../../../duo/application/review_prompt.dart';
import '../../../proof/domain/proof_labels.dart' show kSupportEmail;

// Coffee tip IAP (`donation_coffee`, consumable). Re-enabled for 1.2.0+89:
// the product now exists in App Store Connect (id 6833075811) and is
// submitted together with this app version. History: App Store Review
// rejected bd240493-bbc3-425f-a286-a8343a50f34f (May 23, 2026, Guideline
// 2.1(b)) when the entry point shipped without a submitted IAP — never ship
// this flag on without the IAP attached to the same review.
const bool _kShowCoffeeDonation = true;

// 둘운완 (D-007) ships one brand palette. The theme picker is hidden and
// AppSettingsNotifier always starts on AppThemeType.smokyPlum, whose colours
// now carry the brand palette. The picker code stays for a later return.
const bool _kShowThemePicker = false;

/// Maps a locale-independent [SettingsErrorCode] to a localized message.
String _settingsErrorText(AppLocalizations l10n, String code) {
  switch (code) {
    case SettingsErrorCode.logoutFailed:
      return l10n.settingsLogoutFailed;
    case SettingsErrorCode.withdrawReauthCancelled:
      return l10n.settingsDeleteAccountReauthCancelled;
    case SettingsErrorCode.withdrawWrongPassword:
      return l10n.settingsDeleteAccountWrongPassword;
    case SettingsErrorCode.withdrawFailed:
    default:
      return l10n.settingsDeleteAccountFailed;
  }
}

/// 설정 화면 - 언어 및 테마 변경
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settingsState =
        ref.watch(settingsViewModelProvider).value ??
        const SettingsState(currentTheme: AppThemeType.smokyPlum);
    // When the user hasn't explicitly chosen a language, resolve which chip to
    // highlight from the actual locale Flutter is rendering with.
    final effectiveLocale =
        settingsState.currentLocale ?? Localizations.localeOf(context);

    // 커피 후원 결과: 결제 스트림에서 비동기로 도착한다.
    ref.listen(iapServiceProvider, (previous, next) {
      final messenger = ScaffoldMessenger.of(context);
      if (next.completedCount > (previous?.completedCount ?? 0)) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.settingsCoffeeThanks)),
        );
      } else if (next.purchaseError != null &&
          next.purchaseError != previous?.purchaseError) {
        messenger.showSnackBar(SnackBar(content: Text(next.purchaseError!)));
      }
    });

    // 연결 끊기 성공 시 토스트 처리 등 (Listen)
    ref.listen(settingsViewModelProvider, (previous, next) {
      if (previous?.value?.isWithdrawing == true &&
          next.value?.isWithdrawing == false &&
          next.value?.errorMessage == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.settingsAccountDeletedSuccess)),
        );
        context.go(AppRoutes.splash);
        return;
      }
      // Every newly-set error, including a failed logout — this listener only
      // ever looked at withdraw transitions, so a failed sign-out said nothing.
      final code = next.value?.errorMessage;
      if (code != null && previous?.value?.errorMessage != code) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_settingsErrorText(l10n, code))));
      }
    });

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          l10n.settingsTitle,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 언어 설정
              Text(
                l10n.settingsLanguage,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              _buildLanguageOption(
                context,
                l10n.settingsLanguageKorean,
                const Locale('ko', ''),
                effectiveLocale,
                () => ref
                    .read(settingsViewModelProvider.notifier)
                    .dispatch(const ChangeLocaleIntent(Locale('ko', ''))),
              ),
              const SizedBox(height: 12),
              _buildLanguageOption(
                context,
                l10n.settingsLanguageEnglish,
                const Locale('en', ''),
                effectiveLocale,
                () => ref
                    .read(settingsViewModelProvider.notifier)
                    .dispatch(const ChangeLocaleIntent(Locale('en', ''))),
              ),
              const SizedBox(height: 32),

              // 테마 설정 — 둘운완은 단일 브랜드 팔레트라 숨김(코드는 유지).
              if (_kShowThemePicker) ...[
                Text(
                  l10n.settingsTheme,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                ..._buildThemeOptions(
                  context,
                  ref,
                  l10n,
                  settingsState.currentTheme,
                ),
                const SizedBox(height: 32),
              ],

              if (kDebugMode) ...[
                // 개발자 옵션
                Text(
                  l10n.settingsDeveloper,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                _buildDeveloperOption(context),
                const SizedBox(height: 32),
              ],

              // 공유 카드 — 짝꿍 카드에 내 인증샷을 넣어도 되는지 (동의).
              Text(
                l10n.sharePhotoConsentSection,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              const SharePhotoConsentTile(),
              const SizedBox(height: 32),

              // 알림 설정 (New)
              _buildTutorialOption(context),
              const SizedBox(height: 12),
              _buildNotificationSettingsOption(context),
              const SizedBox(height: 32),

              // 지원 (Support) 섹션은 커피 후원 IAP가 App Store Connect에서
              // 승인된 뒤에만 표시한다. 미승인 상태에서 진입점을 노출하면
              // Apple Review가 Guideline 2.1(b)로 거부함.
              if (_kShowCoffeeDonation) ...[
                Text(
                  l10n.settingsSupport,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                _buildLinkOption(
                  key: const ValueKey('settings-rate-app'),
                  title: l10n.settingsRateApp,
                  subtitle: l10n.settingsRateAppSubtitle,
                  onTap: _openStoreReviewPage,
                ),
                const SizedBox(height: 12),
                _buildDonationOption(context, ref),
                const SizedBox(height: 32),
              ],

              // 정보 — 개인정보처리방침 · 이용약관 · 고객지원. Always shown
              // (Guideline 5.1.1(i): the policy must be reachable in the app).
              Text(
                l10n.settingsAboutSection,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              _buildLinkOption(
                key: const ValueKey('settings-privacy-policy'),
                title: l10n.settingsPrivacyPolicy,
                onTap: () => _openLink(Uri.parse(kPrivacyPolicyUrl)),
              ),
              const SizedBox(height: 12),
              _buildLinkOption(
                key: const ValueKey('settings-terms'),
                title: l10n.settingsTermsOfUse,
                onTap: () => _openLink(Uri.parse(kTermsOfUseUrl)),
              ),
              const SizedBox(height: 12),
              _buildLinkOption(
                key: const ValueKey('settings-contact-support'),
                title: l10n.settingsContactSupport,
                subtitle: kSupportEmail,
                onTap: () => _openLink(
                  supportMailUri(subject: l10n.settingsContactSupportSubject),
                ),
              ),
              const SizedBox(height: 32),

              // 계정 관리
              Text(
                l10n.settingsAccount,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              _buildLogoutOption(context),
              const SizedBox(height: 12),
              _buildWithdrawOption(context),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLink(Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    final opened = await ref.read(externalLinkLauncherProvider)(uri);
    if (!opened) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.settingsLinkOpenFailed(kSupportEmail))),
      );
    }
  }

  /// The store page where a review is written. Opened only when the person
  /// taps the link (the OS prompt is asked elsewhere, see review_prompt.dart).
  Future<void> _openStoreReviewPage() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    final opened = await openStoreReviewPage(
      ref.read(storeReviewPageOpenerProvider),
      surface: 'settings',
    );
    if (!opened) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.settingsStoreUnavailable)),
      );
    }
  }

  Widget _buildLinkOption({
    required Key key,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(
                  Icons.open_in_new,
                  size: 18,
                  color: AppColors.textDisabled,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationSettingsOption(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          context.pushNamed('notification-settings');
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.settingsNotifications, // '알림 설정'
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.textDisabled),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialOption(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          context.push(AppRoutes.tutorial);
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsTutorialTitle,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.settingsTutorialDesc,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.textDisabled),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogoutOption(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showLogoutDialog(context),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsLogout,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.settingsLogoutDesc,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.textDisabled),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showLogoutDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.settingsLogoutDialogTitle),
        content: Text(l10n.settingsLogoutDialogContent),
        actions: [
          TextButton(
            onPressed: () => context.pop(false),
            child: Text(l10n.settingsCancel),
          ),
          TextButton(
            onPressed: () => context.pop(true),
            child: Text(
              l10n.settingsLogoutConfirm,
              style: TextStyle(color: AppColors.primary),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      ref
          .read(settingsViewModelProvider.notifier)
          .dispatch(const LogoutIntent());
    }
  }

  Widget _buildWithdrawOption(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Deletion runs over the network with the row still on screen. Without this
    // the screen looked completely idle and the row stayed tappable, so an
    // impatient user got the confirm dialog again mid-deletion.
    final isWithdrawing =
        ref.watch(settingsViewModelProvider).value?.isWithdrawing ?? false;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: isWithdrawing ? null : () => _showWithdrawDialog(context),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsDeleteAccount,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: isWithdrawing
                              ? AppColors.textDisabled
                              : AppColors.error,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isWithdrawing
                            ? l10n.settingsDeletingAccount
                            : l10n.settingsDeleteAccountDesc,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isWithdrawing)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(
                        AppColors.textDisabled,
                      ),
                    ),
                  )
                else
                  Icon(Icons.chevron_right, color: AppColors.textDisabled),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showWithdrawDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.settingsDeleteAccountDialogTitle),
        content: Text(l10n.settingsDeleteAccountDialogContent),
        actions: [
          TextButton(
            onPressed: () => context.pop(false),
            child: Text(l10n.settingsCancel),
          ),
          TextButton(
            onPressed: () => context.pop(true),
            child: Text(
              l10n.settingsDelete,
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    // An email account confirms with its password (Google / Apple sign in
    // again in their own sheet, started by the view model).
    String? password;
    if (ref.read(authServiceProvider).deletionNeedsPassword) {
      password = await _askPassword(context);
      if (password == null || !context.mounted) return;
    }
    ref
        .read(settingsViewModelProvider.notifier)
        .dispatch(WithdrawAccountIntent(password: password));
  }

  Future<String?> _askPassword(BuildContext context) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) {
        final l10n = AppLocalizations.of(context)!;
        return AlertDialog(
          title: Text(l10n.settingsDeleteAccountPasswordTitle),
          content: TextField(
            key: const ValueKey('withdraw-password'),
            controller: controller,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              hintText: l10n.settingsDeleteAccountPasswordHint,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.settingsCancel),
            ),
            TextButton(
              onPressed: () {
                final value = controller.text;
                if (value.isEmpty) return;
                Navigator.pop(context, value);
              },
              child: Text(
                l10n.settingsDelete,
                style: TextStyle(color: AppColors.error),
              ),
            ),
          ],
        );
      },
    ).whenComplete(controller.dispose);
  }

  Widget _buildDeveloperOption(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          context.push(AppRoutes.developer);
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsDeveloper,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.settingsDeveloperDesc,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.textDisabled),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLanguageOption(
    BuildContext context,
    String label,
    Locale locale,
    Locale currentLocale,
    VoidCallback onTap,
  ) {
    final isSelected = locale.languageCode == currentLocale.languageCode;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.primary.withValues(alpha: 0.1)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.divider,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (isSelected)
                  Icon(Icons.check_circle, color: AppColors.primary, size: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 모든 테마 옵션 리스트. 각 row 사이 12px 간격이 자동으로 들어간다.
  List<Widget> _buildThemeOptions(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    AppThemeType currentTheme,
  ) {
    final entries = <(AppThemeType, String)>[
      (AppThemeType.smokyPlum, l10n.settingsThemeSmokyPlum),
      (AppThemeType.deepOlive, l10n.settingsThemeDeepOlive),
      (AppThemeType.pacific, l10n.settingsThemePacific),
      (AppThemeType.roseMocha, l10n.settingsThemeRoseMocha),
      (AppThemeType.lavenderDusk, l10n.settingsThemeLavenderDusk),
    ];

    final widgets = <Widget>[];
    for (var i = 0; i < entries.length; i++) {
      final (theme, label) = entries[i];
      if (i > 0) widgets.add(const SizedBox(height: 12));
      widgets.add(
        _buildThemeOption(
          context,
          label,
          theme,
          currentTheme,
          () => ref
              .read(settingsViewModelProvider.notifier)
              .dispatch(ChangeThemeIntent(theme)),
        ),
      );
    }
    return widgets;
  }

  Widget _buildThemeOption(
    BuildContext context,
    String label,
    AppThemeType theme,
    AppThemeType currentTheme,
    VoidCallback onTap,
  ) {
    final isSelected = theme == currentTheme;
    final palette = AppColors.paletteFor(theme);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.primary.withValues(alpha: 0.1)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.divider,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // primary/secondary 색 미리보기 — 사용자가 어떤 톤인지
                // 라벨만 보고 짐작하지 않아도 되도록.
                _ThemeSwatch(
                  primary: palette.primary,
                  secondary: palette.secondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (isSelected)
                  Icon(Icons.check_circle, color: AppColors.primary, size: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDonationOption(BuildContext context, WidgetRef ref) {
    // Watch IAP State
    final iapState = ref.watch(iapServiceProvider);
    final l10n = AppLocalizations.of(context)!;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () async {
          if (!iapState.isAvailable) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.settingsStoreUnavailable)),
            );
            return;
          }
          if (iapState.isPurchasing) return;
          // Errors and the thank-you arrive asynchronously through the
          // purchase stream; the ref.listen in build() shows them.
          await ref.read(iapServiceProvider.notifier).buyCoffee();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Text('☕', style: TextStyle(fontSize: 20)),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsBuyDeveloperCoffee,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (iapState.isPurchasing)
                        Text(
                          l10n.settingsCoffeePurchasing,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.primary,
                          ),
                        )
                      else
                        Text(
                          l10n.settingsCoffeeSubtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.textDisabled),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 테마 선택 row 좌측에 띄우는 2-tone 색 미리보기.
///
/// primary가 좌측 ⅔ + secondary가 우측 ⅓로 살짝 겹친 원형 칩. 사용자가 라벨만
/// 보고 어떤 톤인지 모르는 일을 피하기 위함.
class _ThemeSwatch extends StatelessWidget {
  final Color primary;
  final Color secondary;

  const _ThemeSwatch({required this.primary, required this.secondary});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // primary (큰 원)
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: primary,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.5),
            ),
          ),
          // secondary (살짝 겹친 원)
          Positioned(
            left: 14,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: secondary,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
