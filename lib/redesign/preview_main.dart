// Browser preview of the Oruv redesign.
//
// Run:  flutter run -d chrome -t lib/redesign/preview_main.dart
//
// Uses in-memory mock data only: no Supabase, auth, or Screen Time calls.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'auth.dart';
import 'home.dart';
import 'onboarding/goal_pages.dart';
import 'onboarding/intro_pages.dart';
import 'onboarding/setup_pages.dart';
import 'shield_widgets.dart';
import 'settings.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

final _nav = GlobalKey<NavigatorState>();

void main() => runApp(const OruvPreviewApp());

class OruvPreviewApp extends StatelessWidget {
  const OruvPreviewApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Oruv redesign preview',
      debugShowCheckedModeBanner: false,
      navigatorKey: _nav,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: OC.bg,
        colorScheme: ColorScheme.fromSeed(seedColor: OC.blue),
        textTheme: GoogleFonts.nunitoTextTheme(),
        splashFactory: NoSplash.splashFactory,
      ),
      builder: (context, child) => _PreviewShell(child: child!),
      home: const SplashPage(),
    );
  }
}

class _PreviewShell extends StatelessWidget {
  const _PreviewShell({required this.child});
  final Widget child;

  static const phone = Size(390, 844);

  void _jump(Widget page, {bool sample = false, bool keep = false}) {
    if (sample) {
      OruvState.i.loadSample();
    } else if (!keep) {
      OruvState.i.reset();
    }
    _nav.currentState?.pushAndRemoveUntil(fadeRoute(page, ms: 350), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // On a real phone-sized browser, show the app full screen.
    if (mq.size.width < 600) return child;

    final screen = MediaQuery(
      data: mq.copyWith(
        size: phone,
        padding: const EdgeInsets.only(top: 54, bottom: 30),
        viewPadding: const EdgeInsets.only(top: 54, bottom: 30),
      ),
      child: child,
    );

    final frame = Container(
      width: phone.width + 24,
      height: phone.height + 24,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF111418),
        borderRadius: BorderRadius.circular(64),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 50,
              offset: const Offset(0, 24)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(52),
        child: Stack(
          children: [
            Positioned.fill(child: screen),
            const IgnorePointer(child: _StatusBar()),
            Positioned(
              bottom: 8,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    width: 134,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final jumps = <(String, VoidCallback)>[
      ('Splash', () => _jump(const SplashPage())),
      ('Name', () => _jump(const NamePage())),
      ('Permissions', () => _jump(const PermissionsPage())),
      ('First focus', () => _jump(const FirstFocusPage())),
      ('Smart Shields', () => _jump(const ShieldsPage())),
      ('Goal', () => _jump(const GoalPage())),
      ('Feel your best', () => _jump(const FeelBestPage())),
      ('Analyzing', () => _jump(const AnalyzingPage())),
      ('Save progress', () => _jump(const SaveProgressPage())),
      ('Email sign-up sheet', () {
        _jump(const SaveProgressPage());
        Future.delayed(const Duration(milliseconds: 400), () {
          final c = _nav.currentContext;
          if (OruvState.i.name.isEmpty) OruvState.i.name = 'Sam';
          if (c != null && c.mounted) showEmailAuth(c);
        });
      }),
      ('Home (empty)', () => _jump(const HomePage())),
      ('Home (shield off)', () => _jump(const HomePage(), sample: true)),
      ('Home (shield on)', () {
        OruvState.i.loadActive();
        _jump(const HomePage(), keep: true);
      }),
      ('Home (schedule running)', () {
        final s = OruvState.i..loadSample();
        final n = DateTime.now();
        final m = n.hour * 60 + n.minute;
        s.addShield(
          name: 'Study time',
          color: s.nextShieldColor(),
          apps: const [Apps.instagram, Apps.tiktok, Apps.youtube],
          startMinute: (m - 30) % 1440 ~/ 5 * 5,
          endMinute: (m + 90) % 1440 ~/ 5 * 5,
          dayList: const [1, 2, 3, 4, 5, 6, 7],
        );
        _jump(const HomePage(), keep: true);
      }),
      ('Settings', () {
        _jump(const HomePage(), sample: true);
        _nav.currentState?.push(MaterialPageRoute(builder: (_) => const SettingsPage()));
      }),
    ];
    final tools = <(String, VoidCallback)>[
      ('Try opening Instagram', () {
        _nav.currentState?.push(fadeRoute(const BlockedAppScreen(app: Apps.instagram), ms: 350));
      }),
      ('Fast-forward 10 min', () => OruvState.i.fastForward(const Duration(minutes: 10))),
    ];

    return Material(
      color: const Color(0xFFE9EEF5),
      child: Row(
        children: [
          SizedBox(
            width: 260,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 36, 12, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Oruv redesign', style: oText(20)),
                  const SizedBox(height: 4),
                  Text('Preview build · mock data',
                      style: oText(12, c: OC.muted, w: FontWeight.w700)),
                  const SizedBox(height: 24),
                  Text('JUMP TO',
                      style: oText(10, c: OC.muted, w: FontWeight.w900)),
                  const SizedBox(height: 8),
                  for (final j in [...jumps, null, ...tools])
                    if (j == null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
                        child: Text('SIMULATE',
                            style: oText(10, c: OC.muted, w: FontWeight.w900)),
                      )
                    else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Pressable(
                        haptic: false,
                        scale: 0.97,
                        onTap: j.$2,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(j.$1, style: oText(13, w: FontWeight.w700)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: FittedBox(child: frame),
              ),
            ),
          ),
          const SizedBox(width: 40),
        ],
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: Stack(
        children: [
          Positioned(
            left: 46,
            top: 18,
            child: Text('9:41', style: oText(16, w: FontWeight.w800)),
          ),
          Positioned(
            top: 11,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 124,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
          const Positioned(
            right: 34,
            top: 19,
            child: Row(children: [
              Icon(Icons.signal_cellular_alt_rounded, size: 17, color: OC.ink),
              SizedBox(width: 4),
              Icon(Icons.wifi_rounded, size: 17, color: OC.ink),
              SizedBox(width: 4),
              Icon(Icons.battery_full_rounded, size: 19, color: OC.ink),
            ]),
          ),
        ],
      ),
    );
  }
}
