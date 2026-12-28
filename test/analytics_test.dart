import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oruv/redesign/state.dart';
import 'package:oruv/redesign/widgets.dart';
import 'package:oruv/services/analytics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sent = <(String, Map<String, Object>)>[];
  final s = OruvState.i;

  List<Map<String, Object>> of(String e) => [for (final x in sent) if (x.$1 == e) x.$2];

  setUp(() {
    s.reset();
    sent.clear();
    Analytics.sink = (e, p) => sent.add((e, p));
  });
  tearDown(() => Analytics.sink = null);

  void start({bool strict = false}) =>
      s.startShield(shield: s.quick, apps: const [Apps.instagram, Apps.tiktok], minutes: 30, strict: strict);

  test('a shield ended early, with a break', () {
    start();
    s.fastForward(const Duration(minutes: 10));
    s.takeBreak(5);
    s.endEarly();
    expect(of('shield_started').single, {'source': 'manual', 'minutes': 30, 'strict': false, 'app_count': 2});
    expect(of('break_taken').single, {'break_minutes': 5, 'break_number': 1, 'minutes_in': 10});
    final end = of('shield_ended').single;
    expect(end['outcome'], 'ended_early');
    expect(end['protected_minutes'], 10);
    expect(end['breaks'], 1);
    s.endEarly(); // nothing running: nothing sent
    expect(of('shield_ended'), hasLength(1));
  });

  test('a finished shield counts once, and strict ones have no breaks', () {
    start(strict: true);
    s.takeBreak(5);
    s.fastForward(const Duration(minutes: 31));
    s.fastForward(const Duration(minutes: 1));
    expect(of('break_taken'), isEmpty);
    expect(of('shield_ended').single['outcome'], 'completed');
  });

  test('own and onboarding shields, never their names', () async {
    s.shields.clear();
    s.addShield(
        name: 'My secret name', color: Colors.red, apps: const [Apps.x], startMinute: 1380, endMinute: 420,
        dayList: const [1, 2]);
    s.starterPlans = [StarterPlan(ShieldTemplate.all.first)];
    await s.createStarterShields();
    final made = of('shield_created');
    expect([for (final m in made) m['source']], ['custom', 'onboarding']);
    expect(made.first['scheduled_minutes'], 480);
    expect(made.last['template'], ShieldTemplate.all.first.key);
    expect('$sent', isNot(contains('secret')));
  });

  test('challenges: quit, finished, and just looking', () {
    s.shields.clear();
    final c = s.challenges.first;
    if (c.shieldId != null) s.shieldById(c.shieldId!);
    expect(sent, isEmpty);

    s.startChallenge(c);
    s.settleChallengeDay(c, true);
    s.quitChallenge(c);
    expect(of('challenge_ended').single,
        {'challenge': c.id, 'outcome': 'quit', 'days_counted': 1, 'days_won': 1});

    s.startChallenge(c);
    for (var i = 0; i < 10; i++) {
      s.settleChallengeDay(c, i != 3);
    }
    s.quitChallenge(c);
    expect(of('challenge_started'), hasLength(2));
    expect(of('challenge_ended'), hasLength(2));
    expect(of('challenge_ended').last,
        {'challenge': c.id, 'outcome': 'finished', 'days_counted': 10, 'days_won': 9});
  });

  testWidgets('onboarding steps, and completed only from its last step', (t) async {
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [OnboardingObserver(initial: 'Welcome')],
      home: const SizedBox(),
    ));
    Analytics.enteredHome(shieldsPlanned: 0); // signed in from Welcome
    expect(of('onboarding_completed'), isEmpty);

    nav.currentState!.pushReplacement(fadeRoute<void>(const SizedBox(), name: 'Name'));
    await t.pumpAndSettle();
    nav.currentState!.pushReplacement(waveRoute<void>(const SizedBox(), name: 'Save progress'));
    await t.pumpAndSettle();
    expect([for (final p in of('onboarding_step_viewed')) (p['step'], p['step_number'])],
        [('Welcome', 1), ('Name', 2), ('Save progress', 10)]);

    Analytics.enteredHome(shieldsPlanned: 2);
    Analytics.enteredHome(shieldsPlanned: 2);
    expect(of('onboarding_completed').single, {'shields_planned': 2});
  });

  test('a failing sink never breaks the app', () {
    Analytics.sink = (_, _) => throw StateError('offline');
    expect(() => Analytics.track('x'), returnsNormally);
  });
}
