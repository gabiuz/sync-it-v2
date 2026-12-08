import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_theme.dart';
import 'package:gpx_lab/app/onboarding_screen.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/auth_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _FakeOnboardingPlatformIoPort
    with
        NoOpHealthPortMixin,
        InMemoryAppPreferencesPortMixin,
        NoOpStickerImagePortMixin
    implements PlatformIoPort {
  _FakeOnboardingPlatformIoPort({
    this.availability = HealthPlatformAvailability.available,
    this.permissionStatus = HealthPermissionStatus.granted,
    this.throwOnRequestPermissions = false,
  });

  final HealthPlatformAvailability availability;
  final HealthPermissionStatus permissionStatus;
  final bool throwOnRequestPermissions;

  int checkAvailabilityCalls = 0;
  int requestPermissionsCalls = 0;

  @override
  Future<HealthPlatformAvailability> checkHealthAvailability() async {
    checkAvailabilityCalls++;
    return availability;
  }

  @override
  Future<HealthPermissionStatus> requestHealthPermissions() async {
    requestPermissionsCalls++;
    if (throwOnRequestPermissions) {
      throw StateError('Health service unavailable');
    }
    return permissionStatus;
  }

  @override
  Future<PickedSourceFile?> pickSourceFile() async => null;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async => const [];

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async =>
      true;

  @override
  Future<void> shareExportFile({
    required String fileName,
    required Uint8List bytes,
  }) async {}

  @override
  Future<bool> isMapTilesAvailable() async => false;

  @override
  Future<void> copyToClipboard(String text) async {}

  @override
  Future<bool> launchExternalUrl(Uri url) async => true;

  @override
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async => null;

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches => const Stream.empty();

  @override
  Future<String?> readRecentSessionsIndex({String? accountId}) async => null;

  @override
  Future<void> writeRecentSessionsIndex(
    String json, {
    String? accountId,
  }) async {}

  @override
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
    String? accountId,
  }) async {}

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    String? accountId,
  }) async =>
      null;

  @override
  Future<void> deleteRecentSessionFiles(
    String sessionId, {
    String? accountId,
  }) async {}

  @override
  Future<void> clearAllRecentSessionFiles({String? accountId}) async {}
}

class _FakeAuthPort implements AuthPort {
  _FakeAuthPort({
    AuthState initialState = const AuthState.guest(),
    this.onSignIn,
  }) : _currentState = initialState;

  final Future<AuthSignInResult> Function(_FakeAuthPort port)? onSignIn;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();
  AuthState _currentState;

  void emitState(AuthState nextState) {
    _currentState = nextState;
    _controller.add(nextState);
  }

  Future<void> dispose() => _controller.close();

  @override
  AuthState get currentState => _currentState;

  @override
  Stream<AuthState> get authStateChanges => _controller.stream;

  @override
  bool get isHistoryGatingActive => false;

  @override
  Future<AuthSignInResult> signIn() async {
    if (onSignIn != null) {
      return onSignIn!(this);
    }
    return const AuthSignInResult(
      outcome: AuthSignInOutcome.unavailable,
      message: 'Coming soon',
    );
  }

  @override
  Future<void> signOut() async {
    emitState(const AuthState.guest());
  }
}

Widget _wrapOnboarding({
  required PlatformIoPort platformIoPort,
  required AuthPort authPort,
  UnitSystem unitSystem = UnitSystem.metric,
  ThemeMode themeMode = ThemeMode.system,
  bool includeHealthStep = true,
  bool initialHealthConnected = false,
  bool isReplay = false,
  ValueChanged<UnitSystem>? onUnitSystemChanged,
  ValueChanged<ThemeMode>? onThemeModeChanged,
  VoidCallback? onHealthConnected,
  VoidCallback? onComplete,
  VoidCallback? onSkip,
}) {
  return MaterialApp(
    theme: GpxLabTheme.light(),
    darkTheme: GpxLabTheme.dark(),
    themeMode: themeMode,
    home: OnboardingScreen(
      platformIoPort: platformIoPort,
      authPort: authPort,
      unitSystem: unitSystem,
      themeMode: themeMode,
      includeHealthStep: includeHealthStep,
      initialHealthConnected: initialHealthConnected,
      isReplay: isReplay,
      onUnitSystemChanged: onUnitSystemChanged ?? (_) {},
      onThemeModeChanged: onThemeModeChanged ?? (_) {},
      onHealthConnected: onHealthConnected,
      onComplete: onComplete ?? () {},
      onSkip: onSkip ?? () {},
    ),
  );
}

void main() {
  group('OnboardingScreen adaptive step flow & navigation', () {
    testWidgets(
      '4-step flow walks Welcome -> Units & Theme -> Health Access -> Account with Back and Skip',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();
        var skippedCount = 0;
        var completedCount = 0;

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: true,
            onSkip: () => skippedCount++,
            onComplete: () => completedCount++,
          ),
        );

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);
        expect(
          find.byKey(const Key('onboarding-visual-welcome-mark')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('onboarding-step-indicator')),
              )
              .data,
          'Step 1 of 4',
        );
        expect(find.byKey(const Key('onboarding-back-button')), findsNothing);
        expect(find.byKey(const Key('onboarding-skip-button')), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                (widget.data?.toLowerCase().contains('fix distance') ?? false),
          ),
          findsWidgets,
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                (widget.data?.toLowerCase().contains('combine') ?? false),
          ),
          findsWidgets,
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text && (widget.data?.contains('Health') ?? false),
          ),
          findsWidgets,
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                (widget.data?.toLowerCase().contains('export') ?? false),
          ),
          findsWidgets,
        );

        // Step 1 -> Step 2 (Units & Theme)
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(find.text('Step 2 of 4'), findsOneWidget);
        expect(find.byKey(const Key('onboarding-back-button')), findsOneWidget);
        expect(find.byKey(const Key('onboarding-skip-button')), findsOneWidget);
        expect(
            find.byKey(const Key('onboarding-units-selector')), findsOneWidget);
        expect(
            find.byKey(const Key('onboarding-theme-selector')), findsOneWidget);

        // Step 2 -> Step 3 (Health Access)
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(find.text('Step 3 of 4'), findsOneWidget);
        expect(find.byKey(const Key('onboarding-skip-button')), findsOneWidget);
        expect(
          find.byKey(const Key('onboarding-connect-health-button')),
          findsOneWidget,
        );

        // Back navigates from Step 3 -> Step 2
        await tester.tap(find.byKey(const Key('onboarding-back-button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 2 of 4'), findsOneWidget);

        // Forward again to Step 3 and Step 4 (Account)
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(find.text('Step 4 of 4'), findsOneWidget);
        expect(find.byKey(const Key('onboarding-skip-button')), findsOneWidget);
        expect(find.text('GPX Lab Account'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-next-button')),
            matching: find.text('Continue without an account'),
          ),
          findsOneWidget,
        );

        // Finish on final step invokes onComplete
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(completedCount, 1);

        // Skip invokes onSkip
        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();
        expect(skippedCount, 1);
      },
    );

    testWidgets(
      '3-step flow skips Health Access when includeHealthStep is false',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: false,
          ),
        );

        expect(find.text('Step 1 of 3'), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 2 of 3'), findsOneWidget);
        expect(
            find.byKey(const Key('onboarding-units-selector')), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 3 of 3'), findsOneWidget);
        expect(find.text('GPX Lab Account'), findsOneWidget);
        expect(
          find.byKey(const Key('onboarding-connect-health-button')),
          findsNothing,
        );
      },
    );
  });

  group('OnboardingScreen Units & Theme live callbacks', () {
    testWidgets(
      'tapping Imperial and theme modes fires callbacks immediately',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();
        final unitChanges = <UnitSystem>[];
        final themeChanges = <ThemeMode>[];

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: false,
            onUnitSystemChanged: unitChanges.add,
            onThemeModeChanged: themeChanges.add,
          ),
        );

        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('onboarding-units-selector')),
            matching: find.text('Imperial'),
          ),
        );
        await tester.pump();
        expect(unitChanges, [UnitSystem.imperial]);

        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('onboarding-theme-selector')),
            matching: find.text('Dark'),
          ),
        );
        await tester.pump();

        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('onboarding-theme-selector')),
            matching: find.text('Light'),
          ),
        );
        await tester.pump();

        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('onboarding-theme-selector')),
            matching: find.text('System'),
          ),
        );
        await tester.pump();

        expect(
          themeChanges,
          [ThemeMode.dark, ThemeMode.light, ThemeMode.system],
        );
      },
    );
  });

  group('OnboardingScreen Health Access outcomes & resilience', () {
    Future<void> advanceToHealthStep(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('onboarding-next-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('onboarding-next-button')));
      await tester.pumpAndSettle();
      expect(find.text('Step 3 of 4'), findsOneWidget);
    }

    testWidgets(
      'granted triggers requestHealthPermissions, fires onHealthConnected, and shows Health connected',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort(
          availability: HealthPlatformAvailability.available,
          permissionStatus: HealthPermissionStatus.granted,
        );
        var connectedCalls = 0;

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: true,
            onHealthConnected: () => connectedCalls++,
          ),
        );

        await advanceToHealthStep(tester);
        await tester.tap(
          find.byKey(const Key('onboarding-connect-health-button')),
        );
        await tester.pumpAndSettle();

        expect(port.checkAvailabilityCalls, 1);
        expect(port.requestPermissionsCalls, 1);
        expect(connectedCalls, 1);
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-health-status')),
            matching: find.textContaining('Health connected'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'denied shows non-blocking notice and keeps Next enabled',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort(
          availability: HealthPlatformAvailability.available,
          permissionStatus: HealthPermissionStatus.denied,
        );

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: true,
          ),
        );

        await advanceToHealthStep(tester);
        await tester.tap(
          find.byKey(const Key('onboarding-connect-health-button')),
        );
        await tester.pumpAndSettle();

        final statusFinder = find.byKey(const Key('onboarding-health-status'));
        expect(statusFinder, findsOneWidget);
        expect(
          find.descendant(
            of: statusFinder,
            matching: find.textContaining('denied'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: statusFinder,
            matching: find.textContaining('import files normally'),
          ),
          findsOneWidget,
        );

        final nextButton = tester.widget<FilledButton>(
          find.byKey(const Key('onboarding-next-button')),
        );
        expect(nextButton.onPressed, isNotNull);
      },
    );

    testWidgets(
      'updateRequired shows non-blocking update notice and keeps Next enabled',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort(
          availability: HealthPlatformAvailability.updateRequired,
        );

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: true,
          ),
        );

        await advanceToHealthStep(tester);
        await tester.tap(
          find.byKey(const Key('onboarding-connect-health-button')),
        );
        await tester.pumpAndSettle();

        expect(port.requestPermissionsCalls, 0);
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-health-status')),
            matching: find.textContaining('update'),
          ),
          findsOneWidget,
        );
        final nextButton = tester.widget<FilledButton>(
          find.byKey(const Key('onboarding-next-button')),
        );
        expect(nextButton.onPressed, isNotNull);
      },
    );

    testWidgets(
      'requestHealthPermissions exception shows friendly inline notice without crashing and keeps Next enabled',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort(
          availability: HealthPlatformAvailability.available,
          throwOnRequestPermissions: true,
        );

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: true,
          ),
        );

        await advanceToHealthStep(tester);
        await tester.tap(
          find.byKey(const Key('onboarding-connect-health-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('onboarding-health-status')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-health-status')),
            matching: find.textContaining('import files normally'),
          ),
          findsOneWidget,
        );
        final nextButton = tester.widget<FilledButton>(
          find.byKey(const Key('onboarding-next-button')),
        );
        expect(nextButton.onPressed, isNotNull);
      },
    );
  });

  group('OnboardingScreen Account step', () {
    Future<void> advanceToAccountStep(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('onboarding-next-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('onboarding-next-button')));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'explains Guest Mode and Activity History and handles StubAuthPort coming-soon notice',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: const StubAuthPort(),
            includeHealthStep: false,
          ),
        );

        await advanceToAccountStep(tester);

        expect(find.textContaining('Guest Mode'), findsWidgets);
        expect(find.textContaining('Activity History'), findsWidgets);
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-sign-in-button')),
            matching: find.text('Sign in / Create Account'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-next-button')),
            matching: find.text('Continue without an account'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('onboarding-sign-in-button')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-account-status')),
            matching: find.textContaining('coming soon'),
          ),
          findsOneWidget,
        );
        final continueButton = tester.widget<FilledButton>(
          find.byKey(const Key('onboarding-next-button')),
        );
        expect(continueButton.onPressed, isNotNull);
      },
    );

    testWidgets(
      'transitions to signed-in summary and Finish Setup when AuthPort signs in',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();
        final authPort = _FakeAuthPort(
          onSignIn: (fake) async {
            fake.emitState(
              const AuthState.signedIn(
                AuthAccount(
                  id: 'athlete-1',
                  email: 'alex@gpxlab.app',
                  displayName: 'Alex Runner',
                ),
              ),
            );
            return const AuthSignInResult(outcome: AuthSignInOutcome.signedIn);
          },
        );
        addTearDown(authPort.dispose);

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: authPort,
            includeHealthStep: false,
          ),
        );

        await advanceToAccountStep(tester);
        await tester.tap(find.byKey(const Key('onboarding-sign-in-button')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-account-status')),
            matching: find.textContaining('Alex Runner'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-next-button')),
            matching: find.text('Finish Setup'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('onboarding-sign-in-button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'displays inline non-blocking error when signIn returns failed or throws',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();
        final failingAuth = _FakeAuthPort(
          onSignIn: (_) async => const AuthSignInResult(
            outcome: AuthSignInOutcome.failed,
            message: 'Account service temporarily unreachable.',
          ),
        );
        addTearDown(failingAuth.dispose);

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: failingAuth,
            includeHealthStep: false,
          ),
        );

        await advanceToAccountStep(tester);
        await tester.tap(find.byKey(const Key('onboarding-sign-in-button')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-account-status')),
            matching: find.textContaining(
              'Account service temporarily unreachable.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('onboarding-next-button')),
              )
              .onPressed,
          isNotNull,
        );

        final throwingAuth = _FakeAuthPort(
          onSignIn: (_) async => throw Exception('Network timeout'),
        );
        addTearDown(throwingAuth.dispose);

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: throwingAuth,
            includeHealthStep: false,
          ),
        );

        await advanceToAccountStep(tester);
        await tester.tap(find.byKey(const Key('onboarding-sign-in-button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('onboarding-account-status')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('onboarding-next-button')),
              )
              .onPressed,
          isNotNull,
        );
      },
    );
  });

  group('OnboardingScreen replay pre-fill', () {
    testWidgets(
      'pre-fills units, theme, Connected Health status without re-prompting, and signed-in account summary',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();
        final authPort = _FakeAuthPort(
          initialState: const AuthState.signedIn(
            AuthAccount(
              id: 'athlete-2',
              email: 'maya@gpxlab.app',
              displayName: 'Maya Trail',
            ),
          ),
        );
        addTearDown(authPort.dispose);

        await tester.pumpWidget(
          _wrapOnboarding(
            platformIoPort: port,
            authPort: authPort,
            unitSystem: UnitSystem.imperial,
            themeMode: ThemeMode.dark,
            includeHealthStep: true,
            initialHealthConnected: true,
            isReplay: true,
          ),
        );

        // Step 1 -> Step 2 (Units & Theme)
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        final unitsSelector = tester.widget<SegmentedButton<UnitSystem>>(
          find.byKey(const Key('onboarding-units-selector')),
        );
        expect(unitsSelector.selected, {UnitSystem.imperial});

        final themeSelector = tester.widget<SegmentedButton<ThemeMode>>(
          find.byKey(const Key('onboarding-theme-selector')),
        );
        expect(themeSelector.selected, {ThemeMode.dark});

        // Step 2 -> Step 3 (Health Access)
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(port.requestPermissionsCalls, 0);
        expect(
          find.byKey(const Key('onboarding-connect-health-button')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-health-status')),
            matching: find.textContaining('Connected'),
          ),
          findsOneWidget,
        );

        // Step 3 -> Step 4 (Account)
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('onboarding-sign-in-button')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-account-status')),
            matching: find.textContaining('Maya Trail'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-next-button')),
            matching: find.text('Finish Setup'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders cleanly without overflow on narrow phone and wide desktop viewports',
      (tester) async {
        final port = _FakeOnboardingPlatformIoPort();

        for (final size in const [Size(320, 568), Size(1280, 800)]) {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            _wrapOnboarding(
              platformIoPort: port,
              authPort: const StubAuthPort(),
              includeHealthStep: true,
            ),
          );
          await tester.pumpAndSettle();

          for (var step = 0; step < 3; step++) {
            await tester.tap(find.byKey(const Key('onboarding-next-button')));
            await tester.pumpAndSettle();
          }

          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
