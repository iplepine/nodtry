import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nod_try/features/duo/application/review_prompt.dart';
import 'package:nod_try/features/settings/presentation/screens/settings_screen.dart';
import 'package:nod_try/l10n/app_localizations.dart';
import 'package:nod_try/providers/repository_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 설정 > 지원의 "별점 남기기": the person opens the store's review page
/// themselves (the OS review prompt is asked elsewhere).
void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<AppLocalizations> pumpSettings(
    WidgetTester tester,
    Future<void> Function() opener,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          storeReviewPageOpenerProvider.overrideWithValue(opener),
        ],
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [Locale('ko')],
          locale: Locale('ko'),
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.delegate.load(const Locale('ko'));
  }

  Future<void> tapRateLink(WidgetTester tester) async {
    final link = find.byKey(const ValueKey('settings-rate-app'));
    await tester.scrollUntilVisible(
      link,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(link);
    await tester.pumpAndSettle();
  }

  testWidgets('the link opens the store review page', (tester) async {
    var opened = 0;
    final l10n = await pumpSettings(tester, () async => opened++);

    expect(find.text(l10n.settingsRateApp), findsOneWidget);
    expect(find.text(l10n.settingsRateAppSubtitle), findsOneWidget);
    await tapRateLink(tester);

    expect(opened, 1);
    expect(find.text(l10n.settingsStoreUnavailable), findsNothing);
  });

  testWidgets('a store that cannot be opened is said so', (tester) async {
    final l10n = await pumpSettings(
      tester,
      () async => throw StateError('no store'),
    );
    await tapRateLink(tester);

    expect(find.text(l10n.settingsStoreUnavailable), findsOneWidget);
  });
}
