import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/apple_auth_service.dart';
import '../services/auth_redirect_service.dart';
import '../services/error_translator.dart';
import '../services/google_auth_service.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Sign-in for the redesign, reusing the app's existing auth services.
/// None of these navigate: the app root reacts to the new session.
class OruvAuth {
  /// False in the web preview, where Supabase isn't set up.
  static bool get available {
    try {
      Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> apple(BuildContext context) async {
    await AppleAuthService.signInWithApple(context);
  }

  static Future<void> google(BuildContext context) async {
    await GoogleAuthService.signInWithGoogle(context);
  }

  static Future<void> signOut() async {
    await GoogleAuthService.signOut();
    await Supabase.instance.client.auth.signOut();
  }

  /// Deletes the account and everything saved with it (shields, sessions,
  /// urges and challenges cascade from auth.users), then signs out, which
  /// takes the app back to the start. False if the server refused.
  static Future<bool> deleteAccount() async {
    final auth = Supabase.instance.client.auth;
    if (auth.currentUser == null) return false;
    try {
      await Supabase.instance.client.rpc('delete_user_account');
    } catch (e) {
      debugPrint('delete_user_account failed: $e');
      return false;
    }
    await GoogleAuthService.signOut();
    try {
      // The user is gone on the server, so only the local session is left.
      await auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
    return true;
  }
}

void _snack(BuildContext context, String msg, {bool error = true}) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: error ? const Color(0xFFE5484D) : OC.ink,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    margin: const EdgeInsets.fromLTRB(20, 0, 20, 30),
    content: Text(msg, style: oText(14, c: Colors.white, w: FontWeight.w700)),
  ));
}

/// Email sign-in / sign-up sheet.
Future<void> showEmailAuth(BuildContext context, {bool startWithSignIn = false}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (_) => _EmailSheet(signIn: startWithSignIn),
  );
}

class _EmailSheet extends StatefulWidget {
  const _EmailSheet({required this.signIn});
  final bool signIn;

  @override
  State<_EmailSheet> createState() => _EmailSheetState();
}

class _EmailSheetState extends State<_EmailSheet> {
  late bool _signIn = widget.signIn;
  late final _name = TextEditingController(text: OruvState.i.name);
  final bool _knowName = OruvState.i.name.isNotEmpty;
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _sentTo;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty || (!_signIn && _name.text.trim().isEmpty)) {
      _snack(context, 'Fill in every field');
      return;
    }
    if (!_signIn && password.length < 8) {
      _snack(context, 'Use at least 8 characters for your password');
      return;
    }
    setState(() => _busy = true);
    final auth = Supabase.instance.client.auth;
    try {
      if (_signIn) {
        await auth.signInWithPassword(email: email, password: password);
        if (mounted) Navigator.pop(context);
      } else {
        await AuthRedirectService.markPendingFlow(AuthRedirectFlow.loginCallback);
        final res = await auth.signUp(
          email: email,
          password: password,
          data: {'full_name': _name.text.trim()},
          emailRedirectTo: AuthRedirectService.emailConfirmRedirectUrl,
        );
        if (res.session != null) {
          await AuthRedirectService.clearPendingFlow(AuthRedirectFlow.loginCallback);
          OruvState.i.name = _name.text.trim();
          if (mounted) Navigator.pop(context);
        } else if (mounted) {
          setState(() => _sentTo = email);
        }
      }
    } on AuthException catch (e) {
      if (!_signIn) await AuthRedirectService.clearPendingFlow(AuthRedirectFlow.loginCallback);
      if (mounted) _snack(context, ErrorTranslator.translateAuthError(e));
    } catch (e) {
      if (mounted) _snack(context, ErrorTranslator.translateAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController c, String hint, {bool secret = false, TextInputType? type, List<String>? fill}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(16)),
        child: TextField(
          controller: c,
          obscureText: secret,
          keyboardType: type,
          autofillHints: fill,
          autocorrect: false,
          textCapitalization: secret || type == TextInputType.emailAddress ? TextCapitalization.none : TextCapitalization.words,
          style: oText(15, w: FontWeight.w700),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: hint,
            hintStyle: oText(15, c: OC.muted, w: FontWeight.w600),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        padding: EdgeInsets.fromLTRB(22, 12, 22, 18 + mq.padding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(color: const Color(0xFFDDE3EA), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 16),
          if (_sentTo != null) ...[
            Text('Check your email', style: oText(24)),
            const SizedBox(height: 8),
            Text('We sent a link to $_sentTo. Open it on this iPhone to finish signing up.',
                style: oText(14, c: OC.inkSoft, w: FontWeight.w600, h: 1.35)),
            const SizedBox(height: 18),
            PillButton(label: 'Done', width: double.infinity, onTap: () => Navigator.pop(context)),
          ] else ...[
            Text(_signIn ? 'Sign in' : 'Create your account', style: oText(24)),
            const SizedBox(height: 16),
            if (!_signIn && !_knowName) _field(_name, 'Your name', fill: const [AutofillHints.name]),
            _field(_email, 'Email', type: TextInputType.emailAddress, fill: const [AutofillHints.email]),
            _field(_password, 'Password',
                secret: true, fill: [_signIn ? AutofillHints.password : AutofillHints.newPassword]),
            const SizedBox(height: 6),
            PillButton(
              label: _busy ? 'One moment…' : (_signIn ? 'Sign in' : 'Create account'),
              width: double.infinity,
              onTap: _busy ? null : _submit,
            ),
            Pressable(
              onTap: () => setState(() => _signIn = !_signIn),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _signIn ? 'New here? Create an account' : 'Have an account? Sign in',
                  textAlign: TextAlign.center,
                  style: oText(14, c: OC.blue, w: FontWeight.w800),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
