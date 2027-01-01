import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:poul_synchro/account.dart';

import '../art/look.dart';
import '../art/poulpe.dart';
import '../family.dart';
import '../theme/poul_theme.dart';
import '../widgets/rows.dart';
import '../widgets/flight.dart';
import 'invite_page.dart';
import 'workshop_page.dart';

/// Rebuilds when somebody signs in or out, or when the profile changes.
class AccountBuilder extends StatelessWidget {
  const AccountBuilder({
    super.key,
    required this.account,
    required this.builder,
  });
  final PoulAccount? account;
  final Widget Function(BuildContext context, PoulAccount? account) builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: account?.changes,
    builder: (context, _) => builder(context, account),
  );
}

extension AccountLook on PoulAccount {
  PoulpeLook get poulpe => PoulpeLook.decode(look);
}

/// « Mon compte », the same in every app.
class AccountPage extends StatelessWidget {
  const AccountPage({
    super.key,
    required this.account,
    required this.app,
    this.family = const PoulFamily(),
    this.extras = const [],
  });

  final PoulAccount account;
  final PoulApp app;
  final PoulFamily family;

  /// What the app adds for somebody signed in, e.g. the shared kitchen.
  final List<Widget> extras;

  static Future<void> open(
    BuildContext context,
    PoulAccount account,
    PoulApp app, {
    List<Widget> extras = const [],
  }) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => AccountPage(account: account, app: app, extras: extras),
    ),
  );

  @override
  Widget build(BuildContext context) => PoulScaffold(
    appBar: AppBar(title: const Text('Mon compte')),
    body: AccountBuilder(
      account: account,
      builder: (context, _) => account.signedIn
          ? _SignedIn(account: account, extras: extras)
          : _SignedOut(account: account, app: app, family: family),
    ),
  );
}

const _pagePadding = EdgeInsets.fromLTRB(16, 12, 16, 28);

class _SignedOut extends StatefulWidget {
  const _SignedOut({
    required this.account,
    required this.app,
    required this.family,
  });
  final PoulAccount account;
  final PoulApp app;
  final PoulFamily family;

  @override
  State<_SignedOut> createState() => _SignedOutState();
}

class _SignedOutState extends State<_SignedOut> {
  late final Future<Set<PoulApp>> _others = widget.family.lenders();
  bool _busy = false;

  Future<void> _continueWith(PoulApp other) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    final answer = await widget.family.askAccount(other);
    if (answer == null) return;
    if (answer == 'none') {
      return say('${other.label} n’a pas encore de compte à partager.');
    }
    if (PoulFamily.onComputer && !await _agrees(other, answer)) return;
    if (mounted) setState(() => _busy = true);
    try {
      await widget.account.signInWithHandover(answer);
    } on AccountException catch (e) {
      say(e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// What Android asks in the other app.
  Future<bool> _agrees(PoulApp other, String handover) async {
    final email = (jsonDecode(handover) as Map)['email'];
    return mounted &&
        (await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Utiliser le même compte ?'),
                content: SizedBox(
                  width: 420,
                  child: Text(
                    '${widget.app.label} va se connecter avec le compte '
                    'PoulApp de ${other.label} : $email. Elle verra ton '
                    'poulpe et ce que tes applis partagent.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Annuler'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Continuer'),
                  ),
                ],
              ),
            ) ??
            false);
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return PoulList(
      padding: _pagePadding,
      maxWidth: 620,
      children: [
        const Center(child: Poulpe(null, size: 150)),
        const SizedBox(height: 12),
        Text(
          'Un compte pour toute la famille Poulp',
          textAlign: TextAlign.center,
          style: PoulText.title(26, weight: FontWeight.w700, color: c.ink),
        ),
        const SizedBox(height: 8),
        Text(
          'Il relie tes appareils et tes applis, et permet de partager avec tes proches. '
          'Tout est chiffré avant de partir. Il est facultatif : ${widget.app.label} marche très bien sans.',
          textAlign: TextAlign.center,
          style: PoulText.body(16, color: c.muted),
        ),
        const SizedBox(height: 20),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: LinearProgressIndicator(),
          ),
        FutureBuilder(
          future: _others,
          builder: (context, others) => Column(
            children: [
              for (final other in others.data ?? const <PoulApp>{})
                if (other != widget.app)
                  PoulRow(
                    title: 'Continuer avec le compte de ${other.label}',
                    leading: Poulpe(other, size: 36),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _busy ? null : () => _continueWith(other),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CreateAccountPage(account: widget.account),
                  ),
                ),
          child: const Text('Créer mon compte'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _busy
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SignInPage(account: widget.account),
                  ),
                ),
          child: const Text('J’ai déjà un compte'),
        ),
      ],
    );
  }
}

class _SignedIn extends StatelessWidget {
  const _SignedIn({required this.account, required this.extras});
  final PoulAccount account;
  final List<Widget> extras;

  Future<void> _rename(BuildContext context) async {
    final field = TextEditingController(text: account.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ton prénom'),
        content: TextField(
          controller: field,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          maxLength: 30,
          onSubmitted: (text) => Navigator.of(context).pop(text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(field.text),
            child: const Text('Garder'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) account.rename(name);
  }

  Future<void> _signOut(BuildContext context) async {
    final sure = await _ask(
      context,
      'Te déconnecter ?',
      'Tes données restent sur cet appareil, mais elles ne seront plus partagées. Pour revenir, il te faudra ton mot de passe ou ta clé de secours.',
      'Me déconnecter',
    );
    if (sure) await account.signOut();
  }

  Future<void> _erase(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final sure = await _ask(
      context,
      'Effacer tes données en ligne ?',
      'Ton poulpe et tout ce que tes appareils partagent seront effacés du serveur, sans retour possible. '
          'Ce qui est sur cet appareil y reste. Ton adresse e-mail, elle, ne peut être retirée que par Louis.',
      'Tout effacer',
    );
    if (!sure) return;
    try {
      await account.erase();
      messenger.showSnackBar(
        const SnackBar(content: Text('Tes données en ligne sont effacées.')),
      );
    } on AccountException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final name = account.name;
    return PoulList(
      padding: _pagePadding,
      maxWidth: 620,
      children: [
        Center(
          child: InkResponse(
            onTap: () => _workshop(context),
            radius: 100,
            child: PersonPoulpe(
              account.poulpe,
              size: 190,
              semanticLabel: 'Ton poulpe',
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 48),
            Flexible(
              child: Text(
                name.isEmpty ? 'Ton prénom ?' : name,
                textAlign: TextAlign.center,
                style: PoulText.title(
                  28,
                  weight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
            ),
            IconButton(
              onPressed: () => _rename(context),
              tooltip: 'Changer de prénom',
              icon: const Icon(Icons.edit_outlined),
            ),
          ],
        ),
        Text(
          account.email ?? '',
          textAlign: TextAlign.center,
          style: PoulText.body(15, color: c.muted),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => _workshop(context),
          icon: const Icon(Icons.brush_outlined),
          label: const Text('Personnaliser mon poulpe'),
        ),
        const SizedBox(height: 14),
        ...extras,
        PoulRow(
          title: 'Clé de secours',
          subtitle: 'La revoir, la copier ou la noter à nouveau',
          leading: const Icon(Icons.key_outlined),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => RescueKeyPage(rescueKey: account.rescueKey),
            ),
          ),
        ),
        InviteRow(account: account),
        _SyncRow(account: account),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => _signOut(context),
          child: const Text('Me déconnecter'),
        ),
        TextButton(
          onPressed: () => _erase(context),
          child: Text(
            'Effacer mes données en ligne',
            style: TextStyle(color: c.negative),
          ),
        ),
      ],
    );
  }

  Future<void> _workshop(BuildContext context) async {
    final look = await WorkshopPage.open(context, account.poulpe);
    if (look != null) account.changeLook(look.encode());
  }
}

class _SyncRow extends StatelessWidget {
  const _SyncRow({required this.account});
  final PoulAccount account;

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: account.synced,
    builder: (context, last) {
      final waiting =
          account.personal.hasUnsent || (last.data?.$2.unreachable ?? 0) > 0;
      return PoulRow(
        title: waiting ? 'En attente d’Internet' : 'À jour',
        subtitle: waiting
            ? 'Tes changements partiront dès que possible'
            : 'Tes appareils ont les mêmes données',
        leading: Icon(
          waiting ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
        ),
      );
    },
  );
}

Future<bool> _ask(
  BuildContext context,
  String title,
  String text,
  String yes,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

class CreateAccountPage extends StatefulWidget {
  const CreateAccountPage({super.key, required this.account});
  final PoulAccount account;

  @override
  State<CreateAccountPage> createState() => _CreateAccountPageState();
}

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
String? _checkEmail(String? text) =>
    _email.hasMatch(text?.trim() ?? '') ? null : 'Adresse incomplète';

class _CreateAccountPageState extends State<CreateAccountPage> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController(),
      _name = TextEditingController(),
      _mail = TextEditingController(),
      _password = TextEditingController();
  PoulpeLook _look = const PoulpeLook();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _mail.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy || !_form.currentState!.validate()) return;
    // The keyboard would hide what goes wrong.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    final navigator = Navigator.of(context);
    try {
      await widget.account.create(
        email: _mail.text,
        password: _password.text,
        name: _name.text,
        look: _look.encode(),
        code: _code.text,
      );
      TextInput.finishAutofillContext();
      if (!mounted) return;
      navigator
        ..pop()
        ..push(
          MaterialPageRoute<void>(
            builder: (_) =>
                RescueKeyPage(rescueKey: widget.account.rescueKey, first: true),
          ),
        );
    } on AccountException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PoulScaffold(
    appBar: AppBar(title: const Text('Créer mon compte')),
    body: Form(
      key: _form,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      child: AutofillGroup(
        child: PoulList(
          padding: _pagePadding,
          maxWidth: 620,
          children: [
            Center(
              child: PersonPoulpe(
                _look,
                size: 150,
                semanticLabel: 'Ton poulpe : ${_look.description}',
              ),
            ),
            Center(
              child: TextButton.icon(
                onPressed: () async {
                  final look = await WorkshopPage.open(context, _look);
                  if (look != null && mounted) setState(() => _look = look);
                },
                icon: const Icon(Icons.brush_outlined),
                label: const Text('Faire mon poulpe'),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: null,
              decoration: const InputDecoration(
                labelText: 'Code d’invitation',
                helperText: 'Demande-le à Louis : trois groupes de quatre',
                helperMaxLines: 2,
              ),
              validator: (text) => SignupCodes.complete(text ?? '')
                  ? null
                  : 'Douze lettres ou chiffres',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              // Password managers only look at the first field they are shown:
              // a name would hide the two they can fill.
              autofillHints: null,
              decoration: const InputDecoration(labelText: 'Prénom'),
              validator: (text) => (text ?? '').trim().isEmpty
                  ? 'Comment t’appelles-tu ?'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mail,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              decoration: const InputDecoration(labelText: 'Adresse e-mail'),
              validator: _checkEmail,
            ),
            const SizedBox(height: 12),
            PasswordField(
              controller: _password,
              isNew: true,
              onSubmitted: _create,
            ),
            const SizedBox(height: 16),
            if (_problem != null) _Problem(_problem!),
            FilledButton(
              onPressed: _busy ? null : _create,
              child: Text(_busy ? 'Un instant…' : 'Créer mon compte'),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: LinearProgressIndicator(),
              ),
          ],
        ),
      ),
    ),
  );
}

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.account});
  final PoulAccount account;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _mail = TextEditingController(),
      _password = TextEditingController(),
      _rescue = TextEditingController();
  bool _withRescue = false, _busy = false;
  String? _problem;

  @override
  void dispose() {
    _mail.dispose();
    _password.dispose();
    _rescue.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    // The keyboard would hide what goes wrong.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await (_withRescue
          ? widget.account.signInWithRescue(_mail.text, _rescue.text)
          : widget.account.signIn(_mail.text, _password.text));
      TextInput.finishAutofillContext();
      if (mounted) Navigator.of(context).pop();
    } on AccountException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = _withRescue && e.problem == AccountProblem.wrongPassword
              ? 'Cette clé ne correspond pas. Vérifie chaque groupe de lettres.'
              : e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PoulScaffold(
    appBar: AppBar(title: const Text('Me connecter')),
    body: Form(
      key: _form,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      child: AutofillGroup(
        child: PoulList(
          padding: _pagePadding,
          maxWidth: 620,
          children: [
            const Center(child: Poulpe(null, size: 120)),
            const SizedBox(height: 16),
            TextFormField(
              controller: _mail,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              decoration: const InputDecoration(labelText: 'Adresse e-mail'),
              validator: _checkEmail,
            ),
            const SizedBox(height: 12),
            if (_withRescue)
              TextFormField(
                controller: _rescue,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Clé de secours',
                  helperText: 'Neuf groupes de quatre lettres ou chiffres',
                  helperMaxLines: 2,
                ),
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? 'Recopie ta clé' : null,
              )
            else
              PasswordField(controller: _password, onSubmitted: _signIn),
            const SizedBox(height: 16),
            if (_problem != null) _Problem(_problem!),
            FilledButton(
              onPressed: _busy ? null : _signIn,
              child: Text(_busy ? 'Un instant…' : 'Me connecter'),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: LinearProgressIndicator(),
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _withRescue = !_withRescue),
              child: Text(
                _withRescue
                    ? 'Utiliser mon mot de passe'
                    : 'Mot de passe oublié ? Utiliser ma clé de secours',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.isNew = false,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final bool isNew;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      // Bitwarden does not know about new passwords.
      if (widget.isNew) AutofillHints.newPassword,
      AutofillHints.password,
    ],
    onFieldSubmitted: (_) => widget.onSubmitted?.call(),
    decoration: InputDecoration(
      labelText: 'Mot de passe',
      helperText: widget.isNew
          ? 'Au moins 10 caractères. Une petite phrase marche très bien.'
          : null,
      helperMaxLines: 2,
      suffixIcon: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: IconButton(
          onPressed: () => setState(() => _hidden = !_hidden),
          tooltip: _hidden ? 'Voir le mot de passe' : 'Cacher le mot de passe',
          icon: Icon(
            _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
        ),
      ),
    ),
    validator: (text) => widget.isNew
        ? (text ?? '').length < 10
              ? 'Au moins 10 caractères'
              : null
        : (text ?? '').isEmpty
        ? 'Ton mot de passe'
        : null,
  );
}

class _Problem extends StatelessWidget {
  const _Problem(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: PoulText.body(
          15,
          weight: FontWeight.w700,
          color: PoulColors.of(context).negative,
        ),
      ),
    ),
  );
}

/// The rescue key, to write down or to copy. Shown right after the account is
/// created, then from the profile.
class RescueKeyPage extends StatefulWidget {
  const RescueKeyPage({super.key, required this.rescueKey, this.first = false});
  final String rescueKey;
  final bool first;

  @override
  State<RescueKeyPage> createState() => _RescueKeyPageState();
}

class _RescueKeyPageState extends State<RescueKeyPage> {
  late bool _shown = widget.first;
  bool _copied = false;

  Future<void> _copy() async {
    await const PoulFamily().copySecret(widget.rescueKey);
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return PoulScaffold(
      appBar: AppBar(
        title: const Text('Clé de secours'),
        automaticallyImplyLeading: !widget.first,
      ),
      body: PoulList(
        padding: _pagePadding,
        maxWidth: 620,
        children: [
          Text(
            'Garde-la dans un endroit sûr, sur papier ou dans ton gestionnaire de mots de passe.',
            style: PoulText.title(22, weight: FontWeight.w700, color: c.ink),
          ),
          const SizedBox(height: 8),
          Text(
            'Elle ouvre ton compte si tu oublies ton mot de passe. Personne d’autre ne la connaît, pas même le serveur : '
            'sans elle, sans mot de passe et sans appareil connecté, ce qui est en ligne est perdu. Ne la donne à personne.',
            style: PoulText.body(16, color: c.muted),
          ),
          const SizedBox(height: 12),
          PoulCard(
            subject: PoulColors.yellow,
            child: _shown
                ? Semantics(
                    label: widget.rescueKey.split('').join(' '),
                    excludeSemantics: true,
                    child: Center(
                      child: Wrap(
                        spacing: 22,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final group in widget.rescueKey.split('-'))
                            Text(
                              group,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2,
                                color: c.ink,
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                : Center(
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => _shown = true),
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Afficher la clé'),
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _copy,
            icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded),
            label: Text(_copied ? 'Clé copiée' : 'Copier la clé'),
          ),
          if (_copied)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Colle-la maintenant dans un endroit sûr : elle reste dans le presse-papiers jusqu’à ce que tu copies autre chose.',
                  textAlign: TextAlign.center,
                  style: PoulText.body(15, color: c.muted),
                ),
              ),
            ),
          if (widget.first) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Je l’ai gardée'),
            ),
          ],
        ],
      ),
    );
  }
}
