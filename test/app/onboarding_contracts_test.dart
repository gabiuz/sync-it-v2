import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_theme.dart';
import 'package:gpx_lab/app/onboarding_visuals.dart';
import 'package:gpx_lab/port/auth_port.dart';

void main() {
  group('AuthPort & StubAuthPort contract', () {
    test(
      'StubAuthPort defaults to Guest Mode, inactive history gating, and non-blocking unavailable sign-in',
      () async {
        const auth = StubAuthPort();
        expect(auth.currentState.status, AuthStatus.guest);
        expect(auth.currentState.isSignedIn, isFalse);
        expect(auth.currentState.account, isNull);
        expect(auth.isHistoryGatingActive, isFalse);
        expect(await auth.authStateChanges.isEmpty, isTrue);

        final result = await auth.signIn();
        expect(result.outcome, AuthSignInOutcome.unavailable);
        expect(result.message, isNotNull);
        expect(result.message, contains('coming soon'));
      },
    );

    test('AuthState.signedIn exposes account and isSignedIn == true', () {
      const account = AuthAccount(
        id: 'user-1',
        email: 'runner@example.com',
        displayName: 'Alex Runner',
      );
      const state = AuthState.signedIn(account);
      expect(state.status, AuthStatus.signedIn);
      expect(state.isSignedIn, isTrue);
      expect(state.account?.displayName, 'Alex Runner');
    });
  });

  group('OnboardingVisuals slot contract', () {
    testWidgets(
      'renders mascot-first Welcome logo and theme-aware placeholders across light/dark themes, and allows swapping each slot independently',
      (tester) async {
        const defaultVisuals = OnboardingVisuals();
        for (final theme in [GpxLabTheme.light(), GpxLabTheme.dark()]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: [
                      defaultVisuals.buildWelcomeVisual(context),
                      defaultVisuals.buildUnitsAndThemeVisual(context),
                      defaultVisuals.buildHealthAccessVisual(context),
                      defaultVisuals.buildAccountVisual(context),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('onboarding-visual-welcome-mark')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('onboarding-visual-welcome-placeholder')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('onboarding-visual-units-theme-placeholder')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('onboarding-visual-health-placeholder')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('onboarding-visual-account-placeholder')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }

        final customVisuals = OnboardingVisuals(
          welcomeVisual: (_) => const SizedBox(
            key: Key('custom-welcome-art'),
            width: 80,
            height: 80,
          ),
          accountVisual: (_) => const SizedBox(
            key: Key('custom-account-art'),
            width: 80,
            height: 80,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: GpxLabTheme.dark(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    customVisuals.buildWelcomeVisual(context),
                    customVisuals.buildUnitsAndThemeVisual(context),
                    customVisuals.buildHealthAccessVisual(context),
                    customVisuals.buildAccountVisual(context),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('custom-welcome-art')), findsOneWidget);
        expect(find.byKey(const Key('custom-account-art')), findsOneWidget);
        expect(
          find.byKey(const Key('onboarding-visual-welcome-mark')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('onboarding-visual-account-placeholder')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('onboarding-visual-units-theme-placeholder')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('onboarding-visual-health-placeholder')),
          findsOneWidget,
        );
      },
    );
  });
}
