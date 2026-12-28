import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

/// Sends Oruv's product events to PostHog.
///
/// Never send names (the user's or a shield's), app identities or onboarding
/// answers such as age: only counts, durations and template keys.
class Analytics {
  /// Where events go. Null until PostHog is set up, so the web preview and
  /// tests send nothing.
  static void Function(String event, Map<String, Object> props)? sink;

  static void usePosthog() {
    sink = (event, props) => unawaited(
          Posthog().capture(eventName: event, properties: props).catchError((_) {}),
        );
  }

  /// Analytics must never break the app, so failures are swallowed.
  static void track(String event, [Map<String, Object> props = const {}]) {
    try {
      sink?.call(event, props);
    } catch (_) {}
  }

  // ---- Onboarding

  /// Onboarding's steps in order, by screen name.
  static const onboardingSteps = [
    'Welcome',
    'Name',
    'Permissions',
    'Choose shields',
    'Set up shields',
    'Smart shields',
    'Goal',
    'Feel your best',
    'Analyzing',
    'Save progress',
  ];

  static bool _finishing = false;

  static void onboardingStep(String name) {
    final i = onboardingSteps.indexOf(name);
    if (i < 0) return;
    _finishing = i == onboardingSteps.length - 1;
    track('onboarding_step_viewed', {'step': name, 'step_number': i + 1});
  }

  /// Call when home opens after sign-in. Only counts people who came through
  /// onboarding's last step, not everyone who signs in.
  static void enteredHome({required int shieldsPlanned}) {
    if (!_finishing) return;
    _finishing = false;
    track('onboarding_completed', {'shields_planned': shieldsPlanned});
  }
}

/// Notes each onboarding page as it opens. [initial] names the app's first
/// route, which Flutter always calls '/'.
class OnboardingObserver extends NavigatorObserver {
  OnboardingObserver({required this.initial});
  final String initial;

  void _opened(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (route is PageRoute && name != null) Analytics.onboardingStep(name == '/' ? initial : name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _opened(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _opened(newRoute);
}
