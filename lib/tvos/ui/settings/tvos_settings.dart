import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/app_localizations.dart';
import '../../../main.dart' show applyTrustAllCerts, trustAllCertsNotifier;
import '../../../providers/auth_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../services/api_service.dart';
import '../../../services/audio_player_service.dart';
import '../../../services/sleep_timer_service.dart';
import '../../../services/user_account_service.dart' show SavedAccount;
import '../../../tv/tv_night_mode.dart';
import '../../../tv/tv_pair_screen.dart';
import '../../../tv/tv_shell.dart' show tvSettingsTop;
import '../tvos_backdrop.dart';
import '../tvos_common.dart';
import '../tvos_focus.dart';
import '../tvos_theme.dart';

const _barSpace = 128.0;

/// The Settings tab: your account and the few choices a remote needs,
/// as rows of glass that step through their values on OK.
class TvosSettings extends StatefulWidget {
  const TvosSettings({super.key});

  @override
  State<TvosSettings> createState() => _TvosSettingsState();
}

class _TvosSettingsState extends State<TvosSettings> {
  static const _skips = [5, 10, 15, 30, 45, 60];
  static const _speeds = [0.8, 0.9, 1.0, 1.1, 1.2, 1.25, 1.3, 1.5, 1.75, 2.0];
  static const _rewinds = [0, 5, 10, 15, 30];
  static const _lengths = [10, 15, 20, 30, 45, 60, 90];
  static const _starts = [20, 21, 22, 23, 0, 1];
  static const _ends = [5, 6, 7, 8, 9];
  static const _nights = [0, 1, 2, 5, 10];

  int? _back;
  int? _forward;
  double? _speed;
  AutoRewindSettings? _rewind;
  int? _length;
  AutoSleepSettings? _auto;

  @override
  void initState() {
    super.initState();
    PlayerSettings.getBackSkip().then((v) => mounted ? setState(() => _back = v) : null);
    PlayerSettings.getForwardSkip().then((v) => mounted ? setState(() => _forward = v) : null);
    PlayerSettings.getDefaultSpeed().then((v) => mounted ? setState(() => _speed = _speeds.contains(v) ? v : 1.0) : null);
    AutoRewindSettings.load().then((v) => mounted ? setState(() => _rewind = v) : null);
    PlayerSettings.getSleepTimerMinutes().then((v) => mounted ? setState(() => _length = _lengths.contains(v) ? v : 30) : null);
    AutoSleepSettings.load().then((v) => mounted ? setState(() => _auto = v) : null);
  }

  static T _next<T>(List<T> values, T v) => values[(values.indexOf(v) + 1) % values.length];

  int get _rewindStep {
    final r = _rewind;
    if (r == null || !r.enabled) return 0;
    return _rewinds.lastWhere((s) => s <= r.maxRewind.round(), orElse: () => 5);
  }

  void _setRewind(int seconds) {
    final r = _rewind ?? const AutoRewindSettings();
    final next = AutoRewindSettings(
      enabled: seconds > 0,
      minRewind: seconds > 0 ? (r.minRewind > seconds ? seconds.toDouble() : r.minRewind) : r.minRewind,
      maxRewind: seconds > 0 ? seconds.toDouble() : r.maxRewind,
      activationDelay: r.activationDelay,
      chapterBarrier: r.chapterBarrier,
      sessionStartRewind: r.sessionStartRewind,
    );
    setState(() => _rewind = next);
    next.save();
  }

  void _saveAuto(AutoSleepSettings s) {
    setState(() => _auto = s);
    s.save();
    SleepTimerService().updateAutoSleepSettings(s);
  }

  static String _host(String url) => Uri.tryParse(url)?.host ?? url;
  static String _hour(int h) => AutoSleepSettings(startHour: h).startLabel;

  Future<void> _switchTo(SavedAccount account) async {
    final auth = context.read<AuthProvider>();
    final lib = context.read<LibraryProvider>();
    if (account.token.isEmpty) return _addAccount();
    auth.beginAccountSwitch();
    try {
      final player = AudioPlayerService();
      if (player.hasBook) {
        await player.pause();
        await player.stop();
      }
      if (!await auth.switchToAccount(account)) return;
      lib.updateAuth(auth);
      await lib.waitForActiveAccountReady();
    } finally {
      auth.finishAccountSwitch();
    }
  }

  Future<void> _addAccount() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TvPairScreen(adding: true)));

  /// One stray press of the remote shouldn't sign anyone out.
  Future<void> _signOut() async {
    final l = AppLocalizations.of(context)!;
    final auth = context.read<AuthProvider>();
    final ok = await showTvosChoice<bool>(
      context,
      title: l.tvSignOutQuestion(auth.username ?? ''),
      choices: [TvosChoice(l.cancel, false), TvosChoice(l.tvSignOut, true)],
    );
    if (ok == true) await auth.logout();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final auth = context.watch<AuthProvider>();
    final others = auth.savedAccounts
        .where((a) => !(a.serverUrl == auth.serverUrl && a.username == auth.username))
        .toList();
    final back = _back;
    final forward = _forward;
    final speed = _speed;
    final length = _length;
    final auto = _auto;
    var first = true;
    FocusNode? top() {
      if (!first) return null;
      first = false;
      return tvSettingsTop;
    }

    return Stack(fit: StackFit.expand, children: [
      const TvosBackdrop(itemId: null, dim: 0.45),
      ListView(
        clipBehavior: Clip.hardEdge,
        padding: const EdgeInsets.fromLTRB(TvosTheme.sideInset, _barSpace + 24, TvosTheme.sideInset, 140),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Header(l.tvSignedInAs),
                Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 8),
                  child: Text(l.signInTvAs(_host(auth.serverUrl ?? ''), auth.username ?? ''), style: TvosTheme.title.copyWith(fontSize: 44)),
                ),
                _Header(l.tvAccounts),
                for (final a in others)
                  _Row(
                    focusNode: top(),
                    icon: Icons.person_rounded,
                    title: l.signInTvAs(_host(a.serverUrl), a.username),
                    onSelect: () => _switchTo(a),
                  ),
                _Row(focusNode: top(), icon: Icons.person_add_alt_1_rounded, title: l.addAccount, onSelect: _addAccount),
                _Row(icon: Icons.logout_rounded, title: l.tvSignOut, onSelect: _signOut),
                _Header(l.tvPlayback),
                if (back != null && forward != null) ...[
                  _Row(
                    icon: Icons.replay_rounded,
                    title: l.tvSkipBack(back),
                    cycle: true,
                    onSelect: () {
                      final v = _next(_skips, back);
                      setState(() => _back = v);
                      PlayerSettings.setBackSkip(v);
                    },
                  ),
                  _Row(
                    icon: Icons.replay_rounded,
                    mirror: true,
                    title: l.tvSkipForward(forward),
                    cycle: true,
                    onSelect: () {
                      final v = _next(_skips, forward);
                      setState(() => _forward = v);
                      PlayerSettings.setForwardSkip(v);
                    },
                  ),
                ],
                if (speed != null)
                  _Row(
                    icon: Icons.speed_rounded,
                    title: l.tvDefaultSpeed(speed.toStringAsFixed(2).replaceAll(RegExp(r'0$'), '')),
                    cycle: true,
                    onSelect: () {
                      final v = _next(_speeds, speed);
                      setState(() => _speed = v);
                      PlayerSettings.setDefaultSpeed(v);
                    },
                  ),
                if (_rewind != null)
                  _Row(
                    icon: Icons.history_rounded,
                    title: _rewindStep == 0 ? l.tvRewindOff : l.tvRewindOnResume(_rewindStep),
                    cycle: true,
                    onSelect: () => _setRewind(_next(_rewinds, _rewindStep)),
                  ),
                _Header(l.tvSleep),
                if (length != null)
                  _Row(
                    icon: Icons.nightlight_round_outlined,
                    title: l.tvSleepDefault(length),
                    cycle: true,
                    onSelect: () {
                      final v = _next(_lengths, length);
                      setState(() => _length = v);
                      PlayerSettings.setSleepTimerMinutes(v);
                    },
                  ),
                if (auto != null) ...[
                  _Row(
                    icon: Icons.schedule_rounded,
                    title: auto.enabled ? l.tvAutoSleepOn : l.tvAutoSleepOff,
                    onSelect: () => _saveAuto(auto.copyWith(enabled: !auto.enabled)),
                  ),
                  if (auto.enabled) ...[
                    _Row(
                      icon: Icons.bedtime_outlined,
                      title: l.tvAutoSleepFrom(_hour(auto.startHour)),
                      cycle: true,
                      onSelect: () => _saveAuto(auto.copyWith(
                        startHour: _next(_starts, _starts.contains(auto.startHour) ? auto.startHour : 22),
                        startMinute: 0,
                      )),
                    ),
                    _Row(
                      icon: Icons.wb_twilight_rounded,
                      title: l.tvAutoSleepUntil(_hour(auto.endHour)),
                      cycle: true,
                      onSelect: () => _saveAuto(auto.copyWith(
                        endHour: _next(_ends, _ends.contains(auto.endHour) ? auto.endHour : 6),
                        endMinute: 0,
                      )),
                    ),
                  ],
                ],
                ValueListenableBuilder<int>(
                  valueListenable: TvAutoNight.minutes,
                  builder: (context, night, _) => _Row(
                    icon: Icons.bedtime_rounded,
                    title: night == 0 ? l.tvAutoNightOff : l.tvAutoNightAfter(night),
                    cycle: true,
                    onSelect: () => TvAutoNight.setMinutes(_next(_nights, _nights.contains(night) ? night : 2)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                  child: Text(l.tvAutoNightHint, style: TvosTheme.tileSubtitle),
                ),
                _Header(l.sectionAdvanced),
                ValueListenableBuilder<bool>(
                  valueListenable: trustAllCertsNotifier,
                  builder: (context, trust, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    // Above the row: it is the last one, and the remote can't scroll past it.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
                      child: Text(
                        trust ? l.trustAllCertificatesOnSubtitle : l.trustAllCertificatesOffSubtitle,
                        style: TvosTheme.tileSubtitle,
                      ),
                    ),
                    _Row(
                      icon: trust ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                      title: l.trustAllCertificates,
                      onSelect: () {
                        applyTrustAllCerts(!trust);
                        PlayerSettings.setTrustAllCerts(!trust);
                      },
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 44, 8, 0),
                  child: Text('Absorb ${ApiService.appVersionFull}', style: TvosTheme.tileSubtitle),
                ),
              ]),
            ),
          ),
        ],
      ),
    ]);
  }
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 36, 8, 14),
        child: Text(text.toUpperCase(), style: TvosTheme.caption),
      );
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onSelect;
  final FocusNode? focusNode;
  final bool cycle;
  final bool mirror;

  const _Row({
    required this.icon,
    required this.title,
    required this.onSelect,
    this.focusNode,
    this.cycle = false,
    this.mirror = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TvosFocusable(
          focusNode: focusNode,
          scale: 1.02,
          radius: 18,
          restShadow: false,
          onSelect: onSelect,
          builder: (context, focused) {
            final fg = focused ? TvosTheme.background : Colors.white;
            Widget ic = Icon(icon, size: 34, color: fg);
            if (mirror) ic = Transform.flip(flipX: true, child: ic);
            return AnimatedContainer(
              duration: TvosTheme.focusDuration,
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
              decoration: BoxDecoration(
                color: focused ? Colors.white : TvosTheme.glass,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: focused ? Colors.white : TvosTheme.glassBorder),
              ),
              child: Row(children: [
                ic,
                const SizedBox(width: 22),
                Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvosTheme.body.copyWith(color: fg))),
                if (cycle) Icon(Icons.unfold_more_rounded, size: 30, color: fg.withValues(alpha: 0.6)),
              ]),
            );
          },
        ),
      );
}
