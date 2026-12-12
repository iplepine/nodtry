import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../utils/analytics.dart';

/// Store review prompts are asked at most this many times, ever (spec §4.10).
const int kMaxReviewPrompts = 3;

/// The 인정 count that asks for a review the first time it is reached.
const int kReviewPropsThreshold = 3;

/// The workout-day counts that ask for a review: someone who keeps coming
/// back, with or without a partner. Asked on a day they worked out.
const int kReviewWorkoutDays = 5;
const int kReviewManyWorkoutDays = 20;

/// The App Store id of 둘운완 (apps.apple.com/kr/app/id6761373605).
const String kAppStoreId = '6761373605';

/// The moments that may ask for a store review.
enum ReviewTrigger {
  /// The couple's first 둘운완 day.
  firstDuoDay('first_duo_day'),

  /// The 3rd 인정 I received.
  thirdProps('third_props'),

  /// My 5th workout day, on a day I worked out (solo users too).
  workoutDays('workout_days_5'),

  /// My 20th workout day, on a day I worked out.
  manyWorkoutDays('workout_days_20');

  const ReviewTrigger(this.id);
  final String id;
}

/// SharedPreferences keys.
abstract final class ReviewPromptPrefKeys {
  /// int: how many times the review was requested.
  static const count = 'review.prompt_count_v1';

  /// String list of [ReviewTrigger.id]s already used.
  static const fired = 'review.prompt_fired_v1';
}

/// The review trigger that is due now, or null. Each trigger asks once; no
/// more than [kMaxReviewPrompts] asks in total.
///
/// The workout-day triggers only ask when [workedOutToday]: right after a
/// workout is logged, never on a visit with nothing done. Reaching the 20th
/// day without having been asked at the 5th (an existing user) asks once,
/// for the 20th.
ReviewTrigger? dueReviewTrigger({
  required bool hadDuoDay,
  required int propsReceived,
  required int promptsShown,
  required Set<String> fired,
  int workoutDays = 0,
  bool workedOutToday = false,
}) {
  if (promptsShown >= kMaxReviewPrompts) return null;
  if (hadDuoDay && !fired.contains(ReviewTrigger.firstDuoDay.id)) {
    return ReviewTrigger.firstDuoDay;
  }
  if (propsReceived >= kReviewPropsThreshold &&
      !fired.contains(ReviewTrigger.thirdProps.id)) {
    return ReviewTrigger.thirdProps;
  }
  if (workedOutToday) {
    if (workoutDays >= kReviewManyWorkoutDays) {
      return fired.contains(ReviewTrigger.manyWorkoutDays.id)
          ? null
          : ReviewTrigger.manyWorkoutDays;
    }
    if (workoutDays >= kReviewWorkoutDays &&
        !fired.contains(ReviewTrigger.workoutDays.id)) {
      return ReviewTrigger.workoutDays;
    }
  }
  return null;
}

/// The OS review dialog behind a seam. Overridden in tests.
abstract class ReviewRequester {
  Future<bool> isAvailable();
  Future<void> requestReview();
}

class InAppReviewRequester implements ReviewRequester {
  const InAppReviewRequester();

  @override
  Future<bool> isAvailable() => InAppReview.instance.isAvailable();

  @override
  Future<void> requestReview() => InAppReview.instance.requestReview();
}

final reviewRequesterProvider = Provider<ReviewRequester>(
  (ref) => const InAppReviewRequester(),
);

/// Opens the store page where a review is written (the App Store's review
/// sheet, the Play listing). Overridden in tests.
final storeReviewPageOpenerProvider = Provider<Future<void> Function()>(
  (ref) =>
      () => InAppReview.instance.openStoreListing(appStoreId: kAppStoreId),
);

/// The "별점 남기기" link: the person asked for the store page themselves,
/// so this is not counted against [kMaxReviewPrompts]. Returns whether the
/// store opened.
Future<bool> openStoreReviewPage(
  Future<void> Function() opener, {
  required String surface,
}) async {
  AnalyticsService.log(AnalyticsEvent.reviewLinkTapped, {'surface': surface});
  try {
    await opener();
    return true;
  } catch (e) {
    debugPrint('[ReviewPrompt] store page not opened: $e');
    return false;
  }
}

/// Remembers how often the review was asked, per device.
class ReviewPromptStore {
  ReviewPromptStore(this._prefs);

  final SharedPreferences _prefs;

  int get promptsShown => _prefs.getInt(ReviewPromptPrefKeys.count) ?? 0;

  Set<String> get fired =>
      (_prefs.getStringList(ReviewPromptPrefKeys.fired) ?? const []).toSet();

  Future<void> recordPrompt(ReviewTrigger trigger) async {
    await _prefs.setInt(ReviewPromptPrefKeys.count, promptsShown + 1);
    await _prefs.setStringList(ReviewPromptPrefKeys.fired, [
      ...fired,
      trigger.id,
    ]);
  }
}

/// Asks the OS for a store review when a trigger is due. Never blocks: the
/// request is fired and forgotten, and any failure is swallowed. The ask is
/// counted before the dialog so a crash can't make it repeat. Returns the
/// trigger that asked, or null.
Future<ReviewTrigger?> maybeRequestReview({
  required ReviewPromptStore store,
  required ReviewRequester requester,
  required bool hadDuoDay,
  required int propsReceived,
  int workoutDays = 0,
  bool workedOutToday = false,
}) async {
  final trigger = dueReviewTrigger(
    hadDuoDay: hadDuoDay,
    propsReceived: propsReceived,
    workoutDays: workoutDays,
    workedOutToday: workedOutToday,
    promptsShown: store.promptsShown,
    fired: store.fired,
  );
  if (trigger == null) return null;
  try {
    // Not available (e.g. no Play Store): try again another day.
    if (!await requester.isAvailable()) return null;
    await store.recordPrompt(trigger);
    AnalyticsService.log(AnalyticsEvent.reviewPromptShown, {
      'trigger': trigger.id,
      'count': store.promptsShown,
    });
    unawaited(
      requester.requestReview().catchError((Object e) {
        debugPrint('[ReviewPrompt] request failed (ignored): $e');
      }),
    );
    return trigger;
  } catch (e) {
    debugPrint('[ReviewPrompt] skipped: $e');
    return null;
  }
}
