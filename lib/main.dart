import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:oruv/redesign/app_root.dart';
import 'package:oruv/services/account_lifecycle_service.dart';
import 'package:oruv/services/analytics.dart';
import 'package:oruv/services/secure_supabase_storage.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// The app loads `.env`. It points at oruv-uat today; copy .env.prod over it
// (or pass --dart-define values) for a production build.

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await dotenv.load(fileName: ".env");
  } catch (e) {
    debugPrint('Note: .env file not loaded or not bundled: $e');
  }

  const defineSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const defineSupabaseAnonKey = String.fromEnvironment('SUPABASE_ANON');

  final supabaseUrl =
      (dotenv.env['SUPABASE_URL']?.trim().isNotEmpty == true
              ? dotenv.env['SUPABASE_URL']
              : defineSupabaseUrl)
          ?.trim() ??
      '';

  final supabaseAnonKey =
      ((dotenv.env['SUPABASE_ANON'] ?? dotenv.env['SUPABASE_ANON_KEY'])
                  ?.trim()
                  .isNotEmpty ==
              true
          ? (dotenv.env['SUPABASE_ANON'] ?? dotenv.env['SUPABASE_ANON_KEY'])
          : defineSupabaseAnonKey)
      ?.trim() ??
      '';

  final supabaseReady = supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  if (supabaseReady) {
    AccountLifecycleService.registerSupabaseUrl(supabaseUrl);
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
      authOptions: FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        localStorage: SecureLocalStorage(
          persistSessionKey: SecureLocalStorage.sessionKeyForUrl(supabaseUrl),
        ),
        pkceAsyncStorage: const SecureGotrueAsyncStorage(),
        // Enforce app-level pending-transaction & PKCE checks before exchanging URIs.
        detectSessionInUri: false,
      ),
    );
  }

  // Initialize PostHog
  const definePosthogApiKey = String.fromEnvironment('POSTHOG_API_KEY');
  const definePosthogHost = String.fromEnvironment('POSTHOG_HOST');

  final rawPosthogKey = dotenv.env['POSTHOG_API_KEY'] ??
      dotenv.env['POSTHOG_KEY'] ??
      definePosthogApiKey;
  final posthogApiKey = rawPosthogKey.trim();

  final rawPosthogHost = dotenv.env['POSTHOG_HOST'] ??
      (definePosthogHost.isNotEmpty
          ? definePosthogHost
          : 'https://us.i.posthog.com');
  final posthogHost = rawPosthogHost.trim();

  if (posthogApiKey.isNotEmpty) {
    try {
      final config = PostHogConfig(posthogApiKey)
        ..host = posthogHost
        ..captureApplicationLifecycleEvents = true
        ..debug = kDebugMode
        ..flushAt = 1;
      await Posthog().setup(config);
      Analytics.usePosthog();
      debugPrint('PostHog successfully initialized with host: $posthogHost');
    } catch (e) {
      debugPrint('Note: PostHog setup failed: $e');
    }
  } else {
    debugPrint(
      'Warning: PostHog API key is empty. Checked POSTHOG_API_KEY and POSTHOG_KEY in .env. Found keys: ${dotenv.env.keys.toList()}',
    );
  }

  if (!supabaseReady) {
    runApp(const _MissingConfig());
    return;
  }
  runApp(const OruvApp());
}

/// Shown instead of crashing when .env has no Supabase settings.
class _MissingConfig extends StatelessWidget {
  const _MissingConfig();

  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(30),
              child: Text('Oruv is missing its Supabase settings (.env).', textAlign: TextAlign.center),
            ),
          ),
        ),
      );
}
