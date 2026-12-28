import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../components/auth/resetPassword.dart';
import '../services/analytics.dart';
import '../services/auth_redirect_service.dart';
import 'auth.dart';
import 'home.dart';
import 'mascot.dart';
import 'onboarding/intro_pages.dart';
import 'settings.dart' as settings;
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// The real app: onboarding until there's a session, then the redesign's
/// home backed by Supabase (oruv-uat or prod, whichever .env points at).
class OruvApp extends StatefulWidget {
  const OruvApp({super.key});

  @override
  State<OruvApp> createState() => _OruvAppState();
}

class _OruvAppState extends State<OruvApp> {
  final _nav = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _links = AppLinks();
  StreamSubscription<AuthState>? _authSub;
  StreamSubscription<Uri>? _linkSub;
  String? _enteredFor;
  late final bool _startSignedIn = Supabase.instance.client.auth.currentSession != null;

  GoTrueClient get _auth => Supabase.instance.client.auth;

  @override
  void initState() {
    super.initState();
    OruvState.i.live = true;
    settings.onSignOut = OruvAuth.signOut;
    settings.onDeleteAccount = OruvAuth.deleteAccount;
    _authSub = _auth.onAuthStateChange.listen(_onAuth);
    _listenForLinks();
    if (_startSignedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _enter(_auth.currentSession!.user));
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }

  void _onAuth(AuthState data) {
    final user = data.session?.user;
    switch (data.event) {
      case AuthChangeEvent.signedIn:
        if (user != null) _enter(user);
      case AuthChangeEvent.signedOut:
        _exit();
      case AuthChangeEvent.passwordRecovery:
        _nav.currentState?.push(MaterialPageRoute(
            settings: const RouteSettings(name: 'Reset password'), builder: (_) => const ResetPasswordScreen()));
      default:
        break;
    }
  }

  Future<void> _enter(User user) async {
    if (_enteredFor == user.id) return;
    _enteredFor = user.id;
    try {
      Posthog().identify(userId: user.id);
    } catch (_) {}
    final s = OruvState.i;
    // A brand-new account made at the end of onboarding: keep its answers.
    final answered = s.mainFocus != null || s.screenTime != null || s.age != null;
    if (answered) await s.saveOnboarding();
    if (s.name.isNotEmpty) await s.saveName();
    final planned = s.starterPlans.length;
    await s.loadLive();
    await s.createStarterShields();
    await s.adoptOnboardingApps();
    s.startPendingFirstShield();
    _nav.currentState?.pushAndRemoveUntil(fadeRoute(const HomePage(), ms: 600, name: 'Home'), (_) => false);
    Analytics.enteredHome(shieldsPlanned: planned);
  }

  Future<void> _exit() async {
    if (_enteredFor == null) return;
    _enteredFor = null;
    try {
      Posthog().reset();
    } catch (_) {}
    await OruvState.i.signedOut();
    OruvState.i.live = true;
    _nav.currentState?.pushAndRemoveUntil(fadeRoute(const SplashPage(), ms: 400, name: 'Welcome'), (_) => false);
  }

  Future<void> _listenForLinks() async {
    try {
      final first = await _links.getInitialLink();
      if (first != null) await _handleLink(first);
    } catch (_) {}
    _linkSub = _links.uriLinkStream.listen(_handleLink, onError: (_) {});
  }

  /// Email-confirmation and password-reset links.
  Future<void> _handleLink(Uri uri) async {
    final check = await AuthRedirectService.validateIncomingUri(uri, currentUserId: _auth.currentUser?.id);
    if (!check.isValid || check.flow == null) return;
    try {
      await _auth.getSessionFromUrl(uri);
      await AuthRedirectService.clearPendingFlow(check.flow!);
      if (check.flow == AuthRedirectFlow.resetPassword && _auth.currentSession != null) {
        _nav.currentState?.push(MaterialPageRoute(
            settings: const RouteSettings(name: 'Reset password'), builder: (_) => const ResetPasswordScreen()));
      }
    } catch (e) {
      _messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('That link has expired. Please try again.')),
      );
    }
  }

  /// Flutter names the first route '/'; this is what it really shows.
  String get _firstScreen => _startSignedIn ? 'Loading' : 'Welcome';

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Oruv',
      debugShowCheckedModeBanner: false,
      navigatorKey: _nav,
      scaffoldMessengerKey: _messenger,
      navigatorObservers: [
        PosthogObserver(nameExtractor: (r) => r.name == '/' ? _firstScreen : r.name),
        OnboardingObserver(initial: _firstScreen),
      ],
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: OC.bg,
        colorScheme: ColorScheme.fromSeed(seedColor: OC.blue),
        textTheme: GoogleFonts.nunitoTextTheme(),
        splashFactory: NoSplash.splashFactory,
      ),
      home: _startSignedIn ? const _Loading() : const SplashPage(),
    );
  }
}

/// Shown while a returning user's data loads.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OC.bg,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 120, height: 130, child: Mascot(face: MascotFace.happy)),
          const SizedBox(height: 18),
          Text('Getting your shields ready…', style: oText(15, c: OC.inkSoft, w: FontWeight.w700)),
        ]),
      ),
    );
  }
}
