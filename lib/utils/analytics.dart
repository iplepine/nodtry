import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

typedef AnalyticsTestSink =
    void Function(String name, Map<String, Object>? parameters);

/// Single seam for product analytics.
///
/// Wraps [FirebaseAnalytics] so call sites never depend on the SDK directly and
/// so a log is always a no-op-safe call (it must never throw into business
/// logic). Mirrors [ErrorReporter] (lib/utils/error_reporter.dart): both are
/// thin static wrappers around a Firebase service installed once at startup.
///
/// Event/param naming follows GA4 rules: names are snake_case, <= 40 chars, and
/// parameter values must be String or num — so [log] sanitizes bools to 1/0 and
/// drops nulls before handing them to the SDK.
class AnalyticsService {
  AnalyticsService._();

  static FirebaseAnalytics get _analytics => FirebaseAnalytics.instance;

  static FirebaseAnalyticsObserver? _observer;
  static AnalyticsTestSink? _testSink;

  @visibleForTesting
  static void setTestSink(AnalyticsTestSink? sink) {
    _testSink = sink;
  }

  /// Configures collection. Call once, after `Firebase.initializeApp()`.
  /// Collection is disabled while debugging to keep the dashboard to real
  /// usage (matches [ErrorReporter.initialize]). Flip the guard temporarily
  /// when verifying events via Firebase DebugView.
  static Future<void> initialize() async {
    try {
      await _analytics.setAnalyticsCollectionEnabled(!kDebugMode);
    } catch (e) {
      debugPrint('[Analytics] initialize failed (ignored): $e');
    }
  }

  /// Navigator observer that auto-logs `screen_view` for every GoRoute push.
  /// Memoized so GoRouter always receives the same instance.
  static NavigatorObserver observer() {
    try {
      return _observer ??= FirebaseAnalyticsObserver(analytics: _analytics);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Analytics] observer unavailable (ignored): $e');
      }
      return NavigatorObserver();
    }
  }

  /// Logs a custom event. Safe to call anywhere; never throws.
  static void log(String name, [Map<String, Object?>? params]) {
    final sanitized = _sanitize(params);
    try {
      _analytics.logEvent(name: name, parameters: sanitized);
    } catch (_) {
      // Reporting must never break the calling flow.
    }
    try {
      _testSink?.call(name, sanitized);
    } catch (_) {
      // A test observer follows the same no-throw contract as Firebase.
    }
    if (kDebugMode) {
      debugPrint('[Analytics] $name ${params ?? ''}');
    }
  }

  /// Firebase reserved `login` event (shows up under Engagement → Events).
  static void logLogin(String method) {
    try {
      _analytics.logLogin(loginMethod: method);
    } catch (_) {
      /* never throw */
    }
    try {
      _testSink?.call('login', {'login_method': method});
    } catch (_) {
      /* never throw */
    }
    if (kDebugMode) debugPrint('[Analytics] login method=$method');
  }

  /// Firebase reserved `purchase` event with monetary value.
  static void logPurchase({
    required double value,
    required String currency,
    String? itemId,
  }) {
    try {
      _analytics.logPurchase(
        value: value,
        currency: currency,
        items: itemId == null
            ? null
            : [AnalyticsEventItem(itemId: itemId, itemName: itemId)],
      );
    } catch (_) {
      /* never throw */
    }
    if (kDebugMode) debugPrint('[Analytics] purchase $itemId $value $currency');
  }

  /// Associates subsequent events with a user (uid only, no other PII).
  static void setUserId(String? uid) {
    try {
      _analytics.setUserId(id: uid);
    } catch (_) {
      /* never throw */
    }
  }

  /// Sets a user property used as a segmentation dimension in the console.
  static void setUserProperty(String name, String? value) {
    try {
      _analytics.setUserProperty(name: name, value: value);
    } catch (_) {
      /* never throw */
    }
  }

  /// GA4 params accept only String/num. Convert bools to 1/0 and drop nulls.
  static Map<String, Object>? _sanitize(Map<String, Object?>? params) {
    if (params == null || params.isEmpty) return null;
    final out = <String, Object>{};
    params.forEach((key, value) {
      if (value == null) return;
      if (value is bool) {
        out[key] = value ? 1 : 0;
      } else if (value is String || value is num) {
        out[key] = value;
      } else {
        out[key] = value.toString();
      }
    });
    return out.isEmpty ? null : out;
  }
}

/// Custom event names. Reserved events (`login`, `purchase`, `screen_view`) are
/// emitted via their dedicated SDK helpers and are intentionally absent here.
class AnalyticsEvent {
  AnalyticsEvent._();

  // Auth / account
  static const loginFailed = 'login_failed';
  static const profileSetupFailed = 'profile_setup_failed';
  static const logout = 'logout';
  static const accountDeleted = 'account_deleted';

  // Activation — partner connect
  /// Legacy name kept for funnel continuity:
  /// `{method: copy|share|kakao_card}`.
  static const inviteCodeShared = 'invite_code_shared';

  /// An invite went out:
  /// `{channel: kakao|other|unknown|copy|kakao_card, surface}`. `kakao_card`
  /// is the KakaoTalk invite card (Kakao Share); `kakao` is KakaoTalk picked
  /// in the share sheet.
  static const inviteShared = 'invite_shared';

  /// A code was found or typed and looked up:
  /// `{source: clipboard|manual|link, matched}`.
  static const inviteCodeDetected = 'invite_code_detected';
  static const connectCodeSubmitted = 'connect_code_submitted';

  /// `{role: inviter|invitee}` — logged once per live link, by
  /// partnerLinkBinderProvider.
  static const partnerConnected = 'partner_connected';

  /// `{kind: preset|custom|removed}` — no nickname text (it's personal).
  static const partnerNicknameSet = 'partner_nickname_set';
  static const connectFailed = 'connect_failed';
  static const partnerDisconnected = 'partner_disconnected';

  // Plan lifecycle
  static const planCreated = 'plan_created';
  static const planApproved = 'plan_approved';
  static const planRejected = 'plan_rejected';

  // Daily practice loop (Now tab)
  static const planCompleted = 'plan_completed';
  static const planSkipped = 'plan_skipped';
  static const planPassed = 'plan_passed';
  static const planRestUsed = 'plan_rest_used';
  static const planRescued = 'plan_rescued';
  static const partnerChecked = 'partner_checked';
  static const partnerCheered = 'partner_cheered';
  static const partnerVerified = 'partner_verified';
  static const pokeSent = 'poke_sent';
  static const pokeAcknowledged = 'poke_acknowledged';
  static const promiseProposed = 'promise_proposed';
  static const promiseResponded = 'promise_responded';
  static const promiseSettlementAcknowledged =
      'promise_settlement_acknowledged';
  static const pilotSettlementRecorded = 'pilot_settlement_recorded';

  // Proof photo (인증샷) + one-tap 인정
  static const proofUploaded = 'proof_uploaded';
  static const partnerReacted = 'partner_reacted';

  // 둘운완 (both kept their promises today) + sharing + store review
  /// `{streak}` — once per day per device, when today becomes a duo day.
  static const duoDoneDay = 'duo_done_day';

  /// `{target: kakao|instagram|copy|save|other|unknown, trigger:
  /// today|milestone|manual, streak, layout: single|together}` — the share
  /// card went out.
  static const shareCardShared = 'share_card_shared';

  /// `{challenge, method: new_plan|existing_plan, day, has_partner}` — a
  /// promise was entered into a seasonal challenge (`day` = which day of the
  /// challenge it was).
  static const challengeJoined = 'challenge_joined';

  /// `{challenge, phase: teaser|running|result}` — the Now tab's challenge
  /// banner was closed by hand.
  static const challengeBannerDismissed = 'challenge_banner_dismissed';

  /// `{source: us|prompt, months_ago, days, has_partner}` — the monthly recap
  /// sheet was opened (`days` = that month's headline days).
  static const recapOpened = 'recap_opened';

  /// `{target, source: us|prompt, months_ago, days, has_partner}` — the
  /// monthly recap card went out.
  static const recapShared = 'recap_shared';

  /// `{trigger: first_duo_day|third_props|workout_days_5|workout_days_20,
  /// count}` — in_app_review was asked (the OS decides whether it actually
  /// shows).
  static const reviewPromptShown = 'review_prompt_shown';

  /// `{surface: settings}` — the "별점 남기기" link opened the store page.
  static const reviewLinkTapped = 'review_link_tapped';

  /// `{kind: coming|pass}` — one-tap answer to a knock.
  static const pokeReplied = 'poke_replied';

  /// `{surface: missed_card}` — encouragement (not 인정) sent.
  static const cheerSent = 'cheer_sent';

  /// `{has_photo}` — a 했어 record saved with "같이 했어" on (the partner is
  /// asked to log theirs).
  static const togetherLogged = 'together_logged';

  /// `{surface: card|notification, outcome: logged|alreadyLogged|unavailable,
  /// has_photo}` — the partner answered "같이 했어" with 나도 했어.
  static const togetherConfirmed = 'together_confirmed';

  // Focus timer
  static const focusTimerStarted = 'focus_timer_started';
  static const focusTimerCompleted = 'focus_timer_completed';
  static const focusTimerCancelled = 'focus_timer_cancelled';

  // Monetization (donation IAP)
  static const donationInitiated = 'donation_initiated';
  static const purchaseFailed = 'purchase_failed';

  // Settings / re-engagement
  static const themeChanged = 'theme_changed';
  static const localeChanged = 'locale_changed';
  static const notificationPermissionResult = 'notification_permission_result';
  static const notificationOpened = 'notification_opened';
  static const notificationBannerShown = 'notification_banner_shown';
  static const notificationBannerTapped = 'notification_banner_tapped';
}

/// User property names (segmentation dimensions).
class AnalyticsUserProperty {
  AnalyticsUserProperty._();

  static const loginMethod = 'login_method';
  static const hasPartner = 'has_partner';
  static const appTheme = 'app_theme';
  static const appLocale = 'app_locale';
}
