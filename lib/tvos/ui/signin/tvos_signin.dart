import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../l10n/app_localizations.dart';
import '../../../main.dart' show applyTrustAllCerts, trustAllCertsNotifier;
import '../../../services/audio_player_service.dart' show PlayerSettings;
import '../../../services/server_backend.dart';
import '../../../services/tv_pairing.dart';
import '../../../tv/tv_keyboard.dart';
import '../tvos_focus.dart';
import '../tvos_theme.dart';

/// The dark canvas under the sign-in screens, with a soft glow.
class _Canvas extends StatelessWidget {
  final Widget child;
  const _Canvas({required this.child});

  @override
  Widget build(BuildContext context) => Theme(
        data: TvosTheme.material(Theme.of(context)),
        child: Scaffold(
          backgroundColor: TvosTheme.background,
          body: Stack(fit: StackFit.expand, children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.6, -0.3),
                  radius: 1.2,
                  colors: [Color(0xFF1B2B3A), TvosTheme.background],
                ),
              ),
            ),
            child,
          ]),
        ),
      );
}

/// Pairing: steps on the left, the QR code the phone scans on the right,
/// and typing the details here for anyone without a phone.
class TvosPairView extends StatelessWidget {
  final TvPairServer? server;
  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback onSignInHere;

  const TvosPairView({
    super.key,
    required this.server,
    required this.busy,
    required this.onRetry,
    required this.onSignInHere,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    Widget code;
    if (busy) {
      code = const SizedBox(width: 400, height: 400, child: Center(child: CircularProgressIndicator(color: Colors.white)));
    } else if (server == null) {
      code = SizedBox(
        width: 400,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(l.tvSignInNoNetwork, textAlign: TextAlign.center, style: TvosTheme.body),
          const SizedBox(height: 28),
          TvosButton(autofocus: true, label: l.tvSignInRetry, onSelect: onRetry),
        ]),
      );
    } else {
      code = ValueListenableBuilder<String>(
        valueListenable: server!.qrUrl,
        builder: (_, url, _) => Container(
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(32),
            boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 60, offset: Offset(0, 30))],
          ),
          child: QrImageView(data: url, version: QrVersions.auto, size: 340, padding: EdgeInsets.zero),
        ),
      );
    }
    return _Canvas(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: TvosTheme.sideInset),
        child: Row(children: [
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ABSORB', style: TvosTheme.caption),
              const SizedBox(height: 18),
              Text(l.tvSignInTitle, style: TvosTheme.title),
              const SizedBox(height: 44),
              _Step(1, l.tvSignInStep1),
              const SizedBox(height: 22),
              _Step(2, l.tvSignInStep2),
              const SizedBox(height: 32),
              Text(l.tvSignInNeedsPhone, style: TvosTheme.small),
              const SizedBox(height: 44),
              TvosButton(
                autofocus: server != null || busy,
                icon: Icons.keyboard_rounded,
                label: l.tvSignInHere,
                onSelect: onSignInHere,
              ),
              const SizedBox(height: 18),
              const _TrustCertificates(),
            ]),
          ),
          const SizedBox(width: 100),
          code,
        ]),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final int number;
  final String text;
  const _Step(this.number, this.text);

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          width: 46,
          height: 46,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: TvosTheme.glass, shape: BoxShape.circle),
          child: Text('$number', style: TvosTheme.label),
        ),
        const SizedBox(width: 20),
        Flexible(child: Text(text, style: TvosTheme.body)),
      ]);
}

/// Signing in by typing: the server, which kind it is, and the account.
class TvosLoginView extends StatelessWidget {
  final TextEditingController server;
  final TextEditingController username;
  final TextEditingController password;
  final ServerBackend backend;
  final ValueChanged<ServerBackend> onBackend;
  final bool busy;
  final String? error;
  final VoidCallback onSignIn;

  const TvosLoginView({
    super.key,
    required this.server,
    required this.username,
    required this.password,
    required this.backend,
    required this.onBackend,
    required this.busy,
    required this.error,
    required this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    Widget kind(ServerBackend b, String label) => Padding(
          padding: const EdgeInsets.only(right: 14),
          child: TvosButton(label: label, prominent: backend == b, fontSize: 22, onSelect: () => onBackend(b)),
        );
    return _Canvas(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 60),
          child: SizedBox(
            width: 860,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ABSORB', style: TvosTheme.caption),
              const SizedBox(height: 14),
              Text(l.tvLoginTitle, style: TvosTheme.title.copyWith(fontSize: 52)),
              const SizedBox(height: 36),
              Row(children: [
                kind(ServerBackend.audiobookshelf, 'Audiobookshelf'),
                kind(ServerBackend.bookorbit, 'BookOrbit'),
              ]),
              const SizedBox(height: 26),
              _Field(controller: server, hint: l.tvLoginServerHint, icon: Icons.dns_rounded, autofocus: true),
              const SizedBox(height: 16),
              _Field(controller: username, hint: l.tvLoginUsername, icon: Icons.person_rounded),
              const SizedBox(height: 16),
              _Field(controller: password, hint: l.loginPassword, icon: Icons.lock_rounded, obscure: true),
              if (error != null) ...[
                const SizedBox(height: 22),
                Text(error!, style: TvosTheme.body.copyWith(color: const Color(0xFFFF8A80))),
              ],
              const SizedBox(height: 36),
              TvosButton(
                prominent: true,
                icon: busy ? Icons.hourglass_top_rounded : Icons.login_rounded,
                label: l.loginSignIn,
                onSelect: busy ? null : onSignIn,
              ),
              const SizedBox(height: 18),
              const _TrustCertificates(),
            ]),
          ),
        ),
      ),
    );
  }
}

/// For a server behind a private certificate, which can't be reached to sign
/// in until it is trusted. Counts from the next connection.
class _TrustCertificates extends StatelessWidget {
  const _TrustCertificates();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: trustAllCertsNotifier,
        builder: (context, trust, _) => TvosButton(
          icon: trust ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
          label: AppLocalizations.of(context)!.trustAllCertificates,
          fontSize: 22,
          onSelect: () {
            applyTrustAllCerts(!trust);
            PlayerSettings.setTrustAllCerts(!trust);
          },
        ),
      );
}

/// A text box that opens the on-screen keyboard on OK.
class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscure;
  final bool autofocus;

  const _Field({required this.controller, required this.hint, required this.icon, this.obscure = false, this.autofocus = false});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final text = controller.text;
          return TvosFocusable(
            autofocus: autofocus,
            scale: 1.03,
            radius: 999,
            restShadow: false,
            onSelect: () => showTvKeyboard(context, controller: controller, obscure: obscure, hint: hint),
            builder: (context, focused) => AnimatedContainer(
              duration: TvosTheme.focusDuration,
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
              decoration: BoxDecoration(
                color: focused ? Colors.white : TvosTheme.glass,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: focused ? Colors.white : TvosTheme.glassBorder),
              ),
              child: Row(children: [
                Icon(icon, size: 32, color: focused ? TvosTheme.background : Colors.white),
                const SizedBox(width: 20),
                Expanded(
                  child: Text(
                    text.isEmpty ? hint : (obscure ? '•' * text.length : text),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TvosTheme.body.copyWith(
                      fontSize: 27,
                      color: focused
                          ? (text.isEmpty ? const Color(0x99000000) : TvosTheme.background)
                          : (text.isEmpty ? TvosTheme.secondary : Colors.white),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}
