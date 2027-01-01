import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:poul_synchro/account.dart';

import '../theme/poul_theme.dart';
import '../widgets/flight.dart';
import '../widgets/rows.dart';

/// « Inviter quelqu'un », for the one person the server lets invite.
class InviteRow extends StatefulWidget {
  const InviteRow({super.key, required this.account});
  final PoulAccount account;

  @override
  State<InviteRow> createState() => _InviteRowState();
}

class _InviteRowState extends State<InviteRow> {
  bool _allowed = false;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    try {
      final allowed = await SignupCodes(widget.account).allowed();
      if (mounted) setState(() => _allowed = allowed);
    } catch (_) {
      // Out of reach: nobody can be invited now.
    }
  }

  @override
  Widget build(BuildContext context) => _allowed
      ? PoulRow(
          title: 'Inviter quelqu’un',
          subtitle: 'Un code pour créer son compte',
          leading: const Icon(Icons.person_add_alt_outlined),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => InvitePage(account: widget.account),
            ),
          ),
        )
      : const SizedBox.shrink();
}

/// The codes that still open an account: make, send, cancel.
class InvitePage extends StatefulWidget {
  const InvitePage({super.key, required this.account});
  final PoulAccount account;

  @override
  State<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<InvitePage> {
  late final _codes = SignupCodes(widget.account);
  List<SignupCode>? _waiting;
  bool _busy = false;
  String? _problem, _copied;

  @override
  void initState() {
    super.initState();
    _run(() async {});
  }

  /// Does [work], then shows what the server has.
  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await work();
      final waiting = await _codes.waiting();
      if (mounted) setState(() => _waiting = waiting);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _problem = const AccountException(AccountProblem.offline).message,
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _copy(SignupCode code) async {
    await Clipboard.setData(ClipboardData(text: code.message));
    if (mounted) setState(() => _copied = code.id);
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final waiting = _waiting;
    return PoulScaffold(
      appBar: AppBar(title: const Text('Inviter quelqu’un')),
      body: PoulList(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        maxWidth: 620,
        children: [
          Text(
            'Sans code, personne ne peut créer de compte.',
            style: PoulText.title(22, weight: FontWeight.w700, color: c.ink),
          ),
          const SizedBox(height: 8),
          Text(
            'Chaque code ouvre un seul compte, pendant sept jours. '
            'La personne aura son propre poulpe et ses propres données : elle ne voit rien des tiennes.',
            style: PoulText.body(16, color: c.muted),
          ),
          const SizedBox(height: 14),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _problem!,
                  style: PoulText.body(
                    15,
                    weight: FontWeight.w700,
                    color: c.negative,
                  ),
                ),
              ),
            ),
          FilledButton.icon(
            onPressed: _busy ? null : () => _run(_codes.create),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Créer un code'),
          ),
          const SizedBox(height: 14),
          if (_busy) const LinearProgressIndicator(),
          for (final code in waiting ?? const <SignupCode>[])
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _card(c, code),
            ),
          if (waiting != null && waiting.isEmpty)
            Text(
              'Aucun code en attente.',
              textAlign: TextAlign.center,
              style: PoulText.body(15, color: c.muted),
            ),
        ],
      ),
    );
  }

  Widget _card(PoulColors c, SignupCode code) {
    final text = code.text, copied = _copied == code.id;
    return PoulCard(
      subject: PoulColors.yellow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text ?? 'Code créé sur un autre appareil',
              semanticsLabel: text?.split('').join(' '),
              style: text == null
                  ? PoulText.body(16, color: c.ink)
                  : TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                      color: c.ink,
                    ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Pas encore utilisé, valable jusqu’au ${code.until}',
            textAlign: TextAlign.center,
            style: PoulText.body(15, color: c.muted),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              if (text != null)
                OutlinedButton.icon(
                  onPressed: () => _copy(code),
                  icon: Icon(copied ? Icons.check_rounded : Icons.copy_rounded),
                  label: Text(
                    copied ? 'Invitation copiée' : 'Copier l’invitation',
                  ),
                ),
              TextButton(
                onPressed: _busy ? null : () => _run(() => _codes.cancel(code)),
                child: const Text('Annuler ce code'),
              ),
            ],
          ),
          if (copied)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Colle-la dans un message à la personne.',
                  textAlign: TextAlign.center,
                  style: PoulText.body(15, color: c.muted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
