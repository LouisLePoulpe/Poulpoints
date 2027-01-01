import 'attachments.dart';
import 'calendar_localizations.dart';

import 'package:flutter_localizations/flutter_localizations.dart';

import 'dart:convert';
import 'dart:async';

import 'cloud/poul_cloud.dart';
import 'cloud/supabase_cloud.dart';
import 'cloud/cloud_login_dialog.dart';
import 'cloud/cloud_sync.dart';
import 'cloud/session_store.dart';
import 'cloud/task_cloud.dart';

import 'task_editor.dart';
import 'task_sections.dart';
import 'task_actions.dart'
    show
        cleanSubtaskTitle,
        moveOccurrence,
        moveSubtask,
        renameSubtask,
        skipOccurrence;
import 'models.dart';
import 'deadline_status.dart';
import 'app_metadata.dart';
import 'default_project.dart';
import 'integration/family_links.dart';
import 'integration/platform_bridge.dart';
import 'integration/projection.dart';
import 'integration/runtime.dart';
import 'project_colors.dart';
export 'models.dart' show Task, Subtask;
import 'storage/task_repository.dart';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:flutter/material.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Conservative network retry: at most one periodic check per minute while
/// the application is in the foreground, and exponential backoff on errors.
Duration cloudRetryDelay(int failures) {
  final capped = failures < 1 ? 1 : (failures > 5 ? 5 : failures);
  final seconds = 15 * (1 << (capped - 1));
  return Duration(seconds: seconds > 240 ? 240 : seconds);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerPoulLicenses();
  IntegrationRuntime.instance.account = await _openAccount();
  await IntegrationRuntime.instance.start();
  runApp(const PoulpointsApp());
}

/// Null without a server, in a browser, or when something is wrong: the tasks
/// never wait for the account.
Future<PoulAccount?> _openAccount() async {
  if (kIsWeb || !PoulServer.known) return null;
  try {
    return openPoulAccount(await getApplicationSupportDirectory());
  } catch (error, stack) {
    debugPrint('PoulApp account: $error\n$stack');
    return null;
  }
}

class PoulpointsApp extends StatefulWidget {
  const PoulpointsApp({
    super.key,
    this.repository,
    this.integrationBridge,
    this.account,
  });

  /// For the tests; otherwise the one opened by [main].
  final PoulAccount? account;
  final TaskRepository? repository;
  final PlatformBridge? integrationBridge;
  @override
  State<PoulpointsApp> createState() => _PoulpointsAppState();
}

class _PoulpointsAppState extends State<PoulpointsApp> {
  ThemeMode themeMode = ThemeMode.system;
  bool monday = true;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(() => monday = prefs.getBool('calendar_monday') ?? true);
      }
    });
  }

  Future<void> changeFirstDay(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('calendar_monday', value);
    if (mounted) setState(() => monday = value);
  }

  PoulAccount? get _account =>
      widget.account ?? IntegrationRuntime.instance.account;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PoulPoints',
    locale: const Locale('fr'),
    supportedLocales: const [Locale('fr')],
    localizationsDelegates: [
      PoulpointsCalendarDelegate(monday),
      ...GlobalMaterialLocalizations.delegates,
    ],
    debugShowCheckedModeBanner: false,
    themeMode: themeMode,
    theme: poulTheme(Brightness.light),
    darkTheme: poulTheme(Brightness.dark),
    home: PoulUpdates(
      app: PoulApp.points,
      account: _account,
      child: TasksPage(
        repository: widget.repository,
        integrationBridge: widget.integrationBridge,
        account: _account,
        monday: monday,
        onFirstDayChanged: changeFirstDay,
        themeMode: themeMode,
        onThemeModeChanged: (mode) => setState(() => themeMode = mode),
      ),
    ),
  );
}

class TasksPage extends StatefulWidget {
  const TasksPage({
    super.key,
    this.repository,
    this.integrationBridge,
    this.account,
    this.monday = true,
    this.onFirstDayChanged,
    required this.themeMode,
    required this.onThemeModeChanged,
  });
  final TaskRepository? repository;
  final PlatformBridge? integrationBridge;
  final PoulAccount? account;
  final bool monday;
  final ValueChanged<bool>? onFirstDayChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> with WidgetsBindingObserver {
  static const _cloudUrlKey = 'poulpoints_supabase_url_v1';
  static const _cloudPublicKeyKey = 'poulpoints_supabase_public_key_v1';
  TaskCloud? _cloud;
  final _accountEvents = <StreamSubscription<Object?>>[];
  final SessionStore _sessionStore = SecureSessionStore();
  Timer? _cloudTimer;
  Timer? _cloudPeriodicTimer;
  bool _cloudSyncing = false;
  bool _cloudReadyForAuto = false;

  /// The same thing was changed on two devices: only the person can choose.
  bool _cloudChoice = false;
  bool _cloudInForeground = true;
  bool get _desktopResident =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
  bool _cloudSyncQueued = false;
  bool _cloudApplying = false;
  int _cloudFailureCount = 0;
  DateTime? _cloudRetryAfter;
  int _localEditRevision = 0;
  String _cloudUrl = '';
  String _cloudPublicKey = '';
  String _cloudStatus = 'Non connecté';
  static const _defaultProjectKey = 'poulpoints_default_project_v1';
  String? _defaultProject;
  static const _syncUrlKey = 'poulpoints_sync_url_v3';
  static const _syncTokenKey = 'poulpoints_sync_token_v3';
  final Map<String, int> _deletions = {};
  String _syncUrl = '';
  String _syncToken = '';
  bool _syncing = false;
  final List<Task> _tasks = [];
  final List<String> _projects = ['Personnel', 'Travail'];
  final Map<String, int> _projectColors = {};

  /// See [TaskSnapshot.projectParents].
  final Map<String, String> _projectParents = {};

  /// See [TaskSnapshot.formerNames].
  final Map<String, String> _formerNames = {};
  Task? _selectedTask;
  bool _showStats = false;
  bool _showSettings = false;
  String _selection = _today;

  /// The category on screen. Apart from [_selection]: PoulPlan may have one
  /// called « Importantes ».
  String? _category;
  bool _searching = false;
  String _search = '';
  bool _loaded = false;
  late final _bridge = widget.integrationBridge ?? PlatformBridge();
  Timer? _bridgeTimer;
  bool _readingCommands = false;
  bool _editorOpen = false;
  bool _widgetApplying = false;
  Future<void> _bridgeWrites = Future.value();
  String _integrationStatus = 'Rappels locaux et widgets Android / KDE Plasma';

  Future<bool> _publishIntegration(TaskSnapshot snapshot) async {
    if (widget.repository != null && widget.integrationBridge == null) {
      return true;
    }
    var succeeded = true;
    final data = projectSnapshot(snapshot);
    _bridgeWrites = _bridgeWrites.then((_) => _bridge.publish(data)).catchError(
      (Object error) {
        succeeded = false;
        if (mounted) {
          setState(
            () => _integrationStatus = 'Actualisation des rappels/widgets impossible. Réessayez depuis les paramètres.',
          );
        }
      },
    );
    await _bridgeWrites;
    return succeeded;
  }

  Future<void> _readWidgetCommands() async {
    if ((widget.repository != null && widget.integrationBridge == null) ||
        _readingCommands ||
        _cloudSyncing ||
        !_canEdit ||
        _saving > 0 ||
        _editorOpen ||
        _saveError != null) {
      return;
    }
    _readingCommands = true;
    try {
      for (final command in await _bridge.commands()) {
        if (!mounted || !_canEdit || _saving > 0 || _editorOpen) return;
        final token = command['token'] as String;
        if (command['action'] == 'open-task') {
          await _bridge.ack(token);
          if (!mounted) return;
          await _openTask(command['id'] as String);
          continue;
        }
        if (command['action'] == 'new') {
          await _bridge.ack(token);
          await _openEditor();
          continue;
        }
        if (['complete', 'snooze'].contains(command['action'])) {
          _widgetApplying = true;
          _saving++;
          try {
            final result = await _repository!.completeFromWidget(
              token,
              command['id'] as String,
              command['revision'] as String,
              snooze: command['action'] == 'snooze',
            );
            if (!mounted) return;
            setState(() => _apply(result.snapshot));
            if (result.changed) {
              _localEditRevision++;
              _scheduleCloudSync();
            }
            if (!await _publishIntegration(result.snapshot)) return;
            if (!result.accepted) {
              await _bridge.reportWidgetError(
                'Tâche déjà modifiée. Le widget a été actualisé.',
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Cette tâche a changé depuis l’affichage du widget. Vérifiez sa nouvelle version.',
                    ),
                  ),
                );
              }
            }
          } finally {
            _widgetApplying = false;
            if (mounted) setState(() => _saving--);
          }
        }
        await _bridge.ack(token);
      }
    } catch (_) {
      await _bridge.reportWidgetError(
        'Validation en attente. Ouvrez PoulPoints pour vérifier vos données.',
      );
      if (mounted) {
        setState(
          () => _integrationStatus =
              'Lecture des actions du widget impossible. Relancez PoulPoints.',
        );
      }
    } finally {
      _readingCommands = false;
    }
  }

  /// Asked by a widget, a reminder or another app of the family.
  Future<void> _openTask(String id) async {
    final matches = _tasks.where((task) => task.id == id);
    if (matches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cette tâche n’est plus disponible.')),
      );
    } else if (MediaQuery.sizeOf(context).width >= 850) {
      setState(() => _selectedTask = matches.first);
    } else {
      await _showTaskDetails(matches.first);
    }
  }

  Future<void> _configureReminders({bool exact = false}) async {
    try {
      final status = await _bridge.permissions(request: !exact, exact: exact);
      await _publishIntegration(_snapshot);
      if (mounted) setState(() => _integrationStatus = status);
    } catch (_) {
      if (mounted) {
        setState(
          () => _integrationStatus =
              'Permissions indisponibles sur cet appareil.',
        );
      }
    }
  }

  TaskRepository? _repository;
  String? _loadError;
  String? _saveError;
  int _saving = 0;
  // A slow cloud request should not prevent working offline.
  bool get _canEdit =>
      _loaded && !_syncing && !_cloudApplying && !_widgetApplying;
  TaskSnapshot get _snapshot => TaskSnapshot(
    tasks: _tasks,
    projects: _projects,
    deleted: _deletions,
    projectColors: _projectColors,
    projectParents: _projectParents,
    formerNames: _formerNames,
  );
  void _apply(TaskSnapshot data) {
    _tasks
      ..clear()
      ..addAll(data.tasks);
    _projects
      ..clear()
      ..addAll(data.projects);
    _projectColors
      ..clear()
      ..addAll(data.projectColors);
    _projectParents
      ..clear()
      ..addAll(data.projectParents);
    _formerNames
      ..clear()
      ..addAll(data.formerNames);
    // Renamed while on screen: its new name. Gone: back to the list.
    if (_category case final shown?) _category = data.currentName(shown);
    _deletions
      ..clear()
      ..addAll(data.deleted);
    _selectedTask = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cloudTimer?.cancel();
    _bridgeTimer?.cancel();
    _cloudPeriodicTimer?.cancel();
    _cloud?.dispose();
    for (final events in _accountEvents) {
      events.cancel();
    }
    widget.account?.beforeLeaving.remove(_beforeLeaving);
    if (widget.repository == null) {
      if (IntegrationRuntime.instance.shared) {
        IntegrationRuntime.instance.uiProcessor = null;
        IntegrationRuntime.instance.uiSync = null;
      } else {
        _repository?.close();
      }
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cloudInForeground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (widget.repository == null && IntegrationRuntime.instance.shared) {
      IntegrationRuntime.instance.uiProcessor = _readWidgetCommands;
      IntegrationRuntime.instance.uiSync = () async {
        if (!_loaded ||
            _saving > 0 ||
            _readingCommands ||
            _cloudSyncing ||
            _editorOpen) {
          throw StateError('Application occupée, réessayer plus tard.');
        }
        await _syncCloud(silent: true);
      };
    }
    // The Linux resident remains active while its window is hidden.
    // Local edits are pushed much sooner (debounced in _save).
    _cloudPeriodicTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      // Ensure an open task list crosses its due time without user input.
      if (mounted &&
          _cloudInForeground &&
          _loaded &&
          _tasks.any((task) => !task.done && task.dueDate != null)) {
        setState(() {});
      }
      if (_desktopResident && _loaded && _cloud == null) {
        // The session vault may only become available after desktop login.
        _restoreCloudSession();
      } else {
        _scheduleCloudSync(delay: Duration.zero);
      }
    });
    if (widget.repository == null || widget.integrationBridge != null) {
      _bridgeTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _readWidgetCommands(),
      );
    }
    if (widget.account case final account?) _followAccount(account);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _cloudInForeground = true;
      widget.account?.start();
      if (_loaded && _cloud == null) unawaited(_restoreCloudSession());
      _readWidgetCommands();
      _scheduleCloudSync(delay: const Duration(milliseconds: 600));
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _cloudInForeground = false;
      // Keep a durable network attempt when the user leaves before debounce.
      unawaited(_bridge.scheduleSync().catchError((Object _) {}));
      if (!_desktopResident) {
        _cloudTimer?.cancel();
        // Nothing goes out while the app is not on screen.
        unawaited(widget.account?.stop());
      }
    }
  }

  /// Coalesces edits, foreground refreshes and retries to protect the free
  /// Supabase quota. A failed network request is retried while the app is open.
  void _scheduleCloudSync({Duration delay = const Duration(seconds: 2)}) {
    if (_cloud?.signedIn != true ||
        !_cloudReadyForAuto ||
        (!_cloudInForeground && !_desktopResident) ||
        !_loaded ||
        _syncing) {
      return;
    }
    if (_cloudSyncing) {
      _cloudSyncQueued = true;
      return;
    }
    final waitUntil = _cloudRetryAfter;
    if (waitUntil != null) {
      final remaining = waitUntil.difference(DateTime.now());
      if (remaining > delay) delay = remaining;
    }
    _cloudTimer?.cancel();
    _cloudTimer = Timer(delay, () {
      if (!mounted) return;
      if (_saving > 0) {
        _scheduleCloudSync(delay: const Duration(seconds: 1));
      } else {
        _syncCloud(silent: true);
      }
    });
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (widget.repository == null && IntegrationRuntime.instance.shared) {
        await IntegrationRuntime.instance.waitUntilIdle();
      }
      _repository ??=
          widget.repository ??
          await (IntegrationRuntime.instance.shared
              ? IntegrationRuntime.instance.repository()
              : TaskRepository.open());
      final data = await _repository!.load(prefs);
      if (!mounted) return;
      setState(() {
        _apply(data);
        _defaultProject = prefs.getString(_defaultProjectKey);
        _syncUrl = prefs.getString(_syncUrlKey) ?? '';
        _syncToken = prefs.getString(_syncTokenKey) ?? '';
        _cloudUrl = prefs.getString(_cloudUrlKey) ?? '';
        _cloudPublicKey = prefs.getString(_cloudPublicKeyKey) ?? '';
        _loaded = true;
        _loadError = null;
      });
      await _publishIntegration(data);
      await _readWidgetCommands();
      await _restoreCloudSession();
      const PoulFamily().onItem((id) {
        if (mounted && !_editorOpen) unawaited(_openTask(id));
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _loadError =
              'Chargement impossible. Vos données ne seront pas remplacées. Fermez toute autre fenêtre PoulPoints puis réessayez. Détail : $error',
        );
      }
    }
  }

  Future<bool> _save({bool forCloud = false}) async {
    if (!_loaded || _repository == null) return false;
    if (!forCloud) _localEditRevision++;
    final snapshot = _snapshot;
    setState(() => _saving++);
    try {
      await _repository!.save(snapshot);
      await _publishIntegration(snapshot);
      if (mounted) setState(() => _saveError = null);
      if (!forCloud) _scheduleCloudSync();
      return true;
    } catch (error) {
      if (mounted) {
        setState(() => _saveError = 'Modifications non sauvegardées : $error');
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving--);
    }
  }

  Future<void> _restorePrevious() async {
    if (!_canEdit || _saving > 0) return;
    try {
      final previous = await _repository!.previous();
      if (!mounted) return;
      if (previous == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Aucune version précédente disponible.'),
          ),
        );
        return;
      }
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restaurer la sauvegarde précédente ?'),
          content: Text(
            'Cette version contient ${previous.tasks.length} tâche(s). Elle remplacera les données affichées. L’état actuel sera conservé comme version précédente.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Restaurer'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final restored = _withCurrentCategories(previous);
      await _repository!.save(restored);
      await _publishIntegration(restored);
      if (mounted) {
        setState(() {
          _apply(restored);
          _saveError = null;
          _localEditRevision++;
        });
        _scheduleCloudSync();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Restauration impossible : $error')),
        );
      }
    }
  }

  /// The categories are also those of PoulPlan: taking older tasks back
  /// neither removes one nor gives a former name again.
  TaskSnapshot _withCurrentCategories(TaskSnapshot old) {
    if (widget.account?.signedIn != true) return old;
    final now = old.renameProjects({
      for (final p in old.projects)
        if (!_projects.contains(p)) p: ?_formerNames[p],
    });
    return now.copyWith(
      projects: {...now.projects, ..._projects}.toList(),
      projectColors: {..._projectColors, ...now.projectColors},
      projectParents: _projectParents,
      formerNames: {..._formerNames, ...now.formerNames},
    );
  }

  void _change(Task changed) {
    if (!_canEdit) return;
    setState(() {
      final i = _tasks.indexWhere((task) => task.id == changed.id);
      if (i >= 0) _tasks[i] = changed;
    });
    if (_selectedTask?.id == changed.id) _selectedTask = changed;
    _save();
  }

  void _delete(Task task) {
    if (!_canEdit) return;
    setState(() {
      _tasks.removeWhere((t) => t.id == task.id);
      _deletions[task.id] = DateTime.now().toUtc().microsecondsSinceEpoch;
      if (_selectedTask?.id == task.id) _selectedTask = null;
    });
    _save();
  }

  Future<CloudBaseline?> _readCloudBaseline(
    SharedPreferences prefs,
    TaskCloud cloud,
  ) async {
    final legacy = CloudSync.loadBaseline(prefs, cloud);
    final data = await _repository!.readCloudCheckpoint();
    if (data == null) return legacy;
    final checkpoint = CloudBaseline.fromJson(data);
    if (checkpoint.identity != CloudSync.identity(cloud)) {
      throw const CloudException(
        'Ce stockage appartient à un autre compte cloud.',
      );
    }
    return checkpoint;
  }

  /// The PoulApp account replaces the other servers wherever there is one.
  void _followAccount(PoulAccount account) {
    account.beforeLeaving.add(_beforeLeaving);
    _accountEvents
      ..add(account.changes.listen((_) => _accountChanged()))
      ..add(
        account.synced.listen((event) {
          if (_cloud != null &&
              event.$1 == account.own(PoulCloud.app) &&
              event.$1.hasChanges) {
            _scheduleCloudSync(delay: Duration.zero);
          }
        }),
      );
    if (_cloudInForeground || _desktopResident) account.start();
  }

  Future<void> _beforeLeaving({required bool erasing}) async {
    if (erasing) await _repository?.forgetCloud();
  }

  /// Signed in, signed out, or just another name or octopus.
  void _accountChanged() {
    final account = widget.account!;
    if (!mounted || !_loaded) return;
    var fresh = true;
    setState(() {
      if (!account.signedIn) {
        _cloud = null;
        _cloudTimer?.cancel();
        _cloudReadyForAuto = false;
        _cloudChoice = false;
        _cloudStatus = 'Tâches gardées sur cet appareil';
      } else if (_cloud == null) {
        _cloud = PoulCloud(account);
        _cloudReadyForAuto = true;
        _cloudFailureCount = 0;
        _cloudRetryAfter = null;
        _cloudStatus = 'Première synchronisation…';
      } else {
        // Another name or octopus: only to draw again.
        fresh = false;
      }
    });
    if (!fresh &&
        account.signedIn &&
        account.categoriesWaiting(PoulApp.points)) {
      // Changed in PoulPlan.
      _scheduleCloudSync(delay: Duration.zero);
    }
    if (fresh) _scheduleCloudSync(delay: const Duration(milliseconds: 400));
  }

  bool _restoringCloudSession = false;
  Future<void> _restoreCloudSession() async {
    if (widget.account != null) {
      _accountChanged();
      return;
    }
    if (_cloudUrl.isEmpty ||
        _cloudPublicKey.isEmpty ||
        _cloud != null ||
        _restoringCloudSession) {
      return;
    }
    _restoringCloudSession = true;
    SupabaseCloud? restored;
    try {
      final saved = await _sessionStore.read();
      if (saved == null || !mounted || _cloud != null) return;
      restored = SupabaseCloud(
        url: _cloudUrl,
        publicKey: _cloudPublicKey,
        sessionStore: _sessionStore,
      );
      restored.restoreSession(saved);
      await _readCloudBaseline(await SharedPreferences.getInstance(), restored);
      if (!mounted || _cloud != null) {
        restored.dispose();
        return;
      }
      setState(() {
        _cloud = restored;
        _cloudReadyForAuto = true;
        _cloudStatus = 'Session restaurée — synchronisation en attente';
      });
      _scheduleCloudSync(delay: const Duration(milliseconds: 400));
    } catch (_) {
      restored?.dispose();
      if (mounted && _cloud == null) {
        setState(
          () => _cloudStatus = _desktopResident
              ? 'Connexion en attente du coffre-fort Linux. Activez et déverrouillez KWallet ; PoulPoints réessaiera automatiquement.'
              : 'Coffre-fort indisponible. La connexion sera restaurée dès son déverrouillage.',
        );
      }
    } finally {
      _restoringCloudSession = false;
    }
  }

  Future<void> _connectCloud() async {
    if (!_loaded || _cloudSyncing) return;
    // The dialog owns and disposes its text controllers when its route
    // actually unmounts, not when showDialog returns at Navigator.pop.
    final details = await showDialog<CloudLoginDetails>(
      context: context,
      builder: (_) => CloudLoginDialog(
        initialUrl: _cloudUrl,
        initialPublicKey: _cloudPublicKey,
      ),
    );
    if (details == null || !mounted) return;
    SupabaseCloud? newCloud;
    try {
      newCloud = SupabaseCloud(
        url: details.url,
        publicKey: details.publicKey,
        sessionStore: _sessionStore,
      );
      await newCloud.signIn(details.email, details.password);
      final prefs = await SharedPreferences.getInstance();
      final existingBaseline = await _readCloudBaseline(prefs, newCloud);
      if (!await prefs.setString(
        CloudSync.identityKey,
        CloudSync.identity(newCloud),
      )) {
        throw const CloudException(
          'Impossible d’associer ce compte au stockage local.',
        );
      }
      var remembered = true;
      try {
        await newCloud.rememberSession();
      } catch (_) {
        remembered = false;
      }
      await prefs.setString(_cloudUrlKey, newCloud.url);
      await prefs.setString(_cloudPublicKeyKey, newCloud.publicKey);
      if (!mounted) {
        newCloud.dispose();
        return;
      }
      _cloudTimer?.cancel();
      _cloud?.dispose();
      setState(() {
        _cloud = newCloud;
        _cloudUrl = newCloud!.url;
        _cloudPublicKey = newCloud.publicKey;
        // A first sync is safe to attempt: the 3-way merge refuses divergent
        // copies with the same ID instead of overwriting them.
        _cloudReadyForAuto = true;
        _cloudFailureCount = 0;
        _cloudRetryAfter = null;
        _cloudSyncQueued = false;
        _cloudStatus = !remembered
            ? 'Coffre-fort indisponible : conservation de la connexion en attente, nouvelle tentative automatique.'
            : existingBaseline == null
            ? 'Connecté — première synchronisation automatique…'
            : 'Connecté — synchronisation automatique active';
      });
      // No manual action required after login. On failure, keep local data
      // intact and retry later; manual sync remains available in Settings.
      _scheduleCloudSync(delay: const Duration(milliseconds: 400));
    } catch (error) {
      newCloud?.dispose();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Connexion refusée : $error')));
      }
    }
  }

  Future<void> _disconnectCloud() async {
    _cloudTimer?.cancel();
    final old = _cloud as SupabaseCloud?;
    try {
      await old?.forgetSession();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Impossible d’effacer la session du coffre-fort. Déverrouillez-le puis réessayez.',
            ),
          ),
        );
      }
      return;
    }
    old?.dispose();
    if (!mounted) return;
    setState(() {
      _cloud = null;
      _cloudStatus = 'Déconnecté — tâches locales conservées';
      _cloudReadyForAuto = false;
      _cloudSyncing = false;
      _cloudSyncQueued = false;
      _cloudRetryAfter = null;
      _cloudFailureCount = 0;
    });
  }

  Future<CloudDecision> _resolveCloudConflict(CloudConflict conflict) async {
    if (!mounted) return CloudDecision.conflict;
    String describe(Map<String, dynamic>? data) {
      if (data == null) return 'Supprimé ou absent';
      if (!data.containsKey('id')) return data.values.join(' · ');
      final t = Task.fromJson(data);
      return [
        t.title,
        'Catégorie : ${t.list}',
        'Terminée : ${t.done ? "oui" : "non"}',
        'Priorité : ${t.priority ? "importante" : "normale"}',
        'Échéance : ${t.dueDate == null ? "aucune" : formatDeadline(t.dueDate!, t.hasDueTime)}',
        'Lieu : ${t.location}',
        'Étiquettes : ${t.tags.join(", ")}',
        'Répétition : ${t.recurrenceRule?.label ?? recurrenceLabels[t.recurrence]}',
        'Rappels : ${t.reminders.join(", ")} minutes avant',
        'Rappel reporté : ${t.snoozedUntil == null ? "aucun" : formatDeadline(t.snoozedUntil!, true)}',
        'Occurrence initiale : ${t.occurrenceAnchor == null ? "aucune" : formatDeadline(t.occurrenceAnchor!, t.hasDueTime)}',
        'Sous-tâches : ${t.subtasks.map((s) => "${s.done ? "✓" : "○"} ${s.title}").join(" ; ")}',
        'Notes : ${t.notes}',
      ].join('\n');
    }

    return await showDialog<CloudDecision>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Choisir la version à conserver'),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Cette donnée a changé sur plusieurs appareils. Le choix s’applique à cet élément entier. Annuler ne remplace aucune version.',
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Sur cet appareil',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SelectableText(describe(conflict.local)),
                    const Divider(),
                    const Text(
                      'Dans le cloud',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SelectableText(describe(conflict.remote)),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annuler'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, CloudDecision.pull),
                child: const Text('Conserver le cloud'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, CloudDecision.push),
                child: const Text('Conserver cet appareil'),
              ),
            ],
          ),
        ) ??
        CloudDecision.conflict;
  }

  Future<void> _syncCloud({bool silent = false}) async {
    final cloud = _cloud;
    if (cloud == null ||
        !cloud.signedIn ||
        _cloudSyncing ||
        _syncing ||
        !_loaded ||
        _repository == null ||
        _saving > 0) {
      return;
    }
    _cloudTimer?.cancel();
    setState(() => _cloudSyncing = true);
    var succeeded = false;
    try {
      // The local Sembast snapshot is durable before any remote write.
      if (!await _save(forCloud: true)) {
        throw StateError('Sauvegarde locale impossible.');
      }
      final localVersion = _localEditRevision;
      // A copy: it does not follow what changes here meanwhile.
      final localCopy = _snapshot;
      final prefs = await SharedPreferences.getInstance();
      final resolve = silent ? null : _resolveCloudConflict;
      final result = cloud is PoulCloud
          ? await cloud.synchronize(
              local: localCopy,
              checkpoint: await _repository!.readCloudCheckpoint(),
              resolve: resolve,
            )
          : await CloudSync.synchronize(
              cloud: cloud,
              local: localCopy,
              baseline: await _readCloudBaseline(prefs, cloud),
              resolve: resolve,
            );
      if (!mounted || _cloud != cloud) return;
      final changedWhileSending =
          _localEditRevision != localVersion || _saving > 0;
      final nextSnapshot = changedWhileSending
          ? rebaseLocalEdits(localCopy, _snapshot, result.snapshot)
          : result.snapshot;
      _cloudSyncQueued = _cloudSyncQueued || changedWhileSending;
      _cloudApplying = true;
      try {
        await _repository!.saveCloud(nextSnapshot, result.baseline.toJson());
        await _publishIntegration(nextSnapshot);
        if (!mounted || _cloud != cloud) return;
        setState(() {
          _apply(nextSnapshot);
          _saveError = null;
        });
      } finally {
        _cloudApplying = false;
      }
      _cloudFailureCount = 0;
      _cloudRetryAfter = null;
      _cloudReadyForAuto = true;
      _cloudChoice = false;
      succeeded = true;
      if (widget.account case final account? when account.signedIn) {
        publishTasks(account, nextSnapshot.tasks);
      }
      if (mounted) {
        setState(() {
          _cloudStatus = 'Synchronisé à ${TimeOfDay.now().format(context)}';
        });
      }
      if (mounted && !silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cloud is PoulCloud
                  ? 'Tes tâches sont à jour.'
                  : 'Cloud PoulApp synchronisé.',
            ),
          ),
        );
      }
    } catch (error) {
      final isConflict =
          error is CloudException &&
          (error.statusCode == 401 ||
              error.statusCode == 403 ||
              error.message.contains('concurrentes') ||
              error.message.contains('Conflit cloud') ||
              error.message.contains('version distante modifiée'));
      if (isConflict) {
        // A human must resolve this safely; never poll on an unresolved
        // conflict or silently choose a winning copy.
        _cloudReadyForAuto = false;
        _cloudRetryAfter = null;
        _cloudChoice = cloud is PoulCloud && error.statusCode == null;
      } else if (_cloudSyncQueued) {
        _cloudFailureCount = 0;
        _cloudRetryAfter = null;
      } else {
        _cloudFailureCount++;
        _cloudRetryAfter = DateTime.now().add(
          cloudRetryDelay(_cloudFailureCount),
        );
      }
      if (mounted && _cloud == cloud) {
        setState(
          () => _cloudStatus = _cloudChoice
              ? 'Une tâche a changé sur deux appareils : à toi de choisir.'
              : isConflict && cloud is PoulCloud
              ? error.message
              : isConflict
              ? 'Intervention nécessaire : synchronisation automatique suspendue. '
                    'Sauvegardez vos tâches avant de le résoudre.'
              : (_cloudSyncQueued
                    ? 'Nouvelle modification : synchronisation en attente…'
                    : 'En attente de connexion : $error'),
        );
        if (!silent) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Cloud : $error')));
        }
      }
    } finally {
      if (mounted && _cloud == cloud) {
        setState(() => _cloudSyncing = false);
        if (_cloudSyncQueued || !succeeded) {
          _cloudSyncQueued = false;
          _scheduleCloudSync();
        }
      }
    }
  }

  Future<void> _syncSettings() async {
    final url = TextEditingController(text: _syncUrl);
    final token = TextEditingController(text: _syncToken);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Synchronisation expérimentale'),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Utilisez un serveur PoulPoints auto-hébergé accessible en HTTPS. Le jeton est enregistré sur cet appareil ; ne l’utilisez pas sur un ordinateur partagé.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: url,
                decoration: const InputDecoration(
                  labelText: 'Adresse HTTPS du serveur',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: token,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Jeton secret'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (accepted == true) {
      _syncUrl = url.text.trim().replaceAll(RegExp(r'/+$'), '');
      _syncToken = token.text.trim();
      if (_syncUrl.isNotEmpty &&
          (!_syncUrl.startsWith('https://') || _syncToken.isEmpty)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Adresse HTTPS et jeton obligatoires.'),
            ),
          );
        }
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_syncUrlKey, _syncUrl);
      await prefs.setString(_syncTokenKey, _syncToken);
      if (mounted) setState(() {});
    }
    url.dispose();
    token.dispose();
  }

  Future<void> _syncNow() async {
    if (_syncing || !_loaded) return;
    if (_syncUrl.isEmpty || _syncToken.isEmpty) {
      await _syncSettings();
      return;
    }
    setState(() => _syncing = true);
    try {
      // Save first so the outgoing snapshot includes all changes on this device.
      if (!await _save()) {
        throw StateError(
          'La sauvegarde locale doit réussir avant la synchronisation.',
        );
      }
      final response = await http
          .post(
            Uri.parse('$_syncUrl/sync'),
            headers: {
              'Authorization': 'Bearer $_syncToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'tasks': _tasks.map((t) => t.toJson()).toList(),
              'deleted': _deletions,
              'projects': _projects,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('Serveur HTTP ${response.statusCode}');
      }
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final received = TaskSnapshot.fromJson({
        'schemaVersion': 3,
        // This server knows nothing of them.
        'projectColors': _projectColors,
        'projectParents': _projectParents,
        'formerNames': _formerNames,
        ...data,
      });
      await _repository!.save(received);
      await _publishIntegration(received);
      if (!mounted) return;
      setState(() => _apply(received));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Synchronisation terminée.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Synchronisation impossible : $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _exportBackup() async {
    if (!_loaded) return;
    final payload = jsonEncode(_snapshot.toJson());
    await Clipboard.setData(ClipboardData(text: payload));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sauvegarde JSON copiée dans le presse-papiers.'),
        ),
      );
    }
  }

  Future<void> _importBackup() async {
    if (!_canEdit) return;
    final pasted = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Importer une sauvegarde JSON'),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: pasted,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: 'Collez votre sauvegarde ici',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Importer'),
          ),
        ],
      ),
    );
    if (accepted == true) {
      try {
        final parsed = jsonDecode(pasted.text) as Map<String, dynamic>;
        final imported = _withCurrentCategories(TaskSnapshot.fromJson(parsed));
        await _repository!.save(imported);
        await _publishIntegration(imported);
        if (!mounted) return;
        setState(() {
          _apply(imported);
          _saveError = null;
          _localEditRevision++;
        });
        _scheduleCloudSync();
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Sauvegarde importée.')));
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Import refusé : $error')));
        }
      }
    }
    pasted.dispose();
  }

  Future<void> _openEditor([Task? existing]) async {
    if (!_canEdit) return;
    final ordered = orderedCategories({
      ..._projects,
      if (_projects.isEmpty) 'Personnel',
      if (existing != null) existing.list,
    }, _projectParents);
    final lists = [for (final c in ordered) c.category];
    final known = {..._projects};
    final useFullScreen = MediaQuery.sizeOf(context).width < 600;
    final editor = TaskEditor(
      existing: existing,
      lists: lists,
      inside: {
        for (final c in ordered)
          if (c.inside) c.category,
      },
      initialList: resolveInitialProject(
        lists,
        selectedProject: _category,
        preferredProject: _preferredProject,
      ),
      fullScreen: useFullScreen,
      // Created from « Aujourd’hui »: it must appear there.
      initialDue: _tab == 0 && !_showSettings ? DateTime.now() : null,
    );
    _editorOpen = true;
    final result = useFullScreen
        ? await Navigator.of(context).push<Task>(
            MaterialPageRoute<Task>(
              fullscreenDialog: true,
              builder: (_) => editor,
            ),
          )
        : await showDialog<Task>(context: context, builder: (_) => editor);
    if (!mounted) return;
    _editorOpen = false;
    if (result == null) return;
    // Its category may have changed its name, or gone, in the meantime.
    final list = known.contains(result.list) && !_projects.contains(result.list)
        ? _formerNames[result.list] ?? categoryAfter(_projects)
        : result.list;
    if (existing == null) {
      setState(() => _tasks.add(result.copyWith(list: list)));
      _save();
    } else {
      _change(result.copyWith(list: list));
    }
  }

  /// The default category, by the name it has now.
  String? get _preferredProject => _projects.contains(_defaultProject)
      ? _defaultProject
      : _formerNames[_defaultProject];

  bool _isToday(DateTime? date) {
    final now = DateTime.now();
    return date != null &&
        date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
  }

  /// In that category, or in one of its sub-categories.
  bool _isIn(Task task, String category) =>
      task.list == category || _projectParents[task.list] == category;

  List<Task> get _visibleTasks {
    final filtered = _tasks.where((task) {
      if (_search.isNotEmpty &&
          ![
            task.title,
            ...task.tags,
          ].join(' ').toLowerCase().contains(_search.toLowerCase())) {
        return false;
      }
      if (_category case final category?) {
        return _isIn(task, category) && !task.done;
      }
      switch (_selection) {
        case 'Aujourd’hui':
          return _isToday(task.dueDate) && !task.done;
        case 'Importantes':
          return task.priority && !task.done;
        case 'Terminées':
          return task.done;
        case 'Toutes':
          return !task.done;
        default:
          return false;
      }
    }).toList();
    filtered.sort((a, b) {
      final priorityCompare = (b.priority ? 1 : 0).compareTo(
        a.priority ? 1 : 0,
      );
      if (priorityCompare != 0) return priorityCompare;
      if (a.dueDate == null && b.dueDate != null) return 1;
      if (b.dueDate == null && a.dueDate != null) return -1;
      return a.dueDate?.compareTo(b.dueDate!) ?? 0;
    });
    return filtered;
  }

  Future<void> _deleteProject(String name) async {
    if (!_canEdit || _cloudSyncing) return;
    final targets = _projects.where((p) => p != name).toList();
    if (targets.isEmpty) {
      targets.add(name == 'Personnel' ? 'Sans catégorie' : 'Personnel');
    }
    final parent = _projectParents[name];
    final hasInside = _projectParents.containsValue(name);
    var target = parent ?? targets.first;
    final count = _tasks.where((t) => t.list == name).length;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text('Supprimer « $name » ?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                [
                  '$count tâche(s), y compris les tâches terminées, seront conservées dans la catégorie choisie.',
                  if (hasInside)
                    'Ses sous-catégories restent, en catégories principales.',
                  if (widget.account?.signedIn ?? false)
                    parent == null
                        ? '« $name » disparaît aussi de PoulPlan ; ses événements y restent, sans catégorie.'
                        : '« $name » disparaît aussi de PoulPlan ; ses événements y passent dans « $parent ».',
                ].join('\n\n'),
              ),
              DropdownButton<String>(
                value: target,
                isExpanded: true,
                items: targets
                    .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                    .toList(),
                onChanged: (v) => update(() => target = v!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Déplacer et supprimer'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted || !_canEdit) return;
    setState(() {
      for (var i = 0; i < _tasks.length; i++) {
        if (_tasks[i].list == name) {
          _tasks[i] = _tasks[i].copyWith(list: target);
        }
      }
      _projects.remove(name);
      _projectColors.remove(name);
      _projectParents.removeWhere((p, into) => p == name || into == name);
      if (!_projects.contains(target)) _projects.add(target);
      _formerNames.removeWhere((_, now) => now == name);
      if (_category == name) _category = target;
      if (_defaultProject == name) _defaultProject = target;
    });
    final saved = await _save();
    if (saved && _defaultProject == target) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_defaultProjectKey, target);
    }
  }

  Future<void> _moveOccurrence(Task task) async {
    final initial = task.dueDate ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2200),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    if (!_tasks.any((t) => t.id == task.id && t.updatedAt == task.updatedAt)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cette tâche a changé. Rouvrez-la avant de déplacer son occurrence.',
          ),
        ),
      );
      return;
    }
    _change(
      moveOccurrence(
        task,
        DateTime(date.year, date.month, date.day, time.hour, time.minute),
      ),
    );
  }

  /// [parent]: where a new one goes at first.
  Future<EditedCategory?> _askCategory({String? current, String? parent}) =>
      showDialog<EditedCategory>(
        context: context,
        builder: (_) => CategoryDialog(
          current: current,
          color: current == null ? null : projectColor(current, _projectColors),
          parent: current == null ? parent : _projectParents[current],
          taken: _projects.where((p) => p != current),
          main: _projectParents.containsValue(current)
              ? null
              : {
                  for (final (:category, :inside) in orderedCategories(
                    _projects,
                    _projectParents,
                  ))
                    if (!inside && category != current)
                      category: projectColor(category, _projectColors),
                },
        ),
      );

  /// Another device may have renamed or removed [parent] meanwhile.
  void _putIn(String name, String? parent) {
    final into = parent == null ? null : _snapshot.currentName(parent);
    if (into == null) {
      _projectParents.remove(name);
    } else {
      _projectParents[name] = into;
    }
    final settled = TaskSnapshot.settledParents(_projects, _projectParents);
    _projectParents
      ..clear()
      ..addAll(settled);
  }

  Future<void> _editProject(String name) async {
    if (!_canEdit) return;
    final shown = projectColor(name, _projectColors).toARGB32();
    final wasIn = _projectParents[name];
    final edited = await _askCategory(current: name);
    if (edited == null || !mounted || !_canEdit) return;
    // Another device may have renamed or removed it meanwhile.
    final now = _snapshot.currentName(name);
    if (now == null) return;
    final wanted = edited.name != name && !_projects.contains(edited.name)
        ? edited.name
        : now;
    final moved = edited.parent != wasIn;
    if (wanted == now && edited.color == shown && !moved) return;
    final next = _snapshot.renameProjects({if (wanted != now) now: wanted});
    setState(() {
      _apply(next);
      // Chosen or not, the colour stays with the category, not with its name.
      if (edited.color case final color?) _projectColors[wanted] = color;
      if (moved) _putIn(wanted, edited.parent);
    });
    await _save();
  }

  Future<void> _createProject([String? within]) async {
    if (!_canEdit) return;
    final created = await _askCategory(parent: within);
    if (created == null || !mounted || !_canEdit) return;
    final (:name, :color, :parent) = created;
    if (_projects.contains(name)) return;
    setState(() {
      _projects.add(name);
      _formerNames.remove(name);
      if (color != null) _projectColors[name] = color;
      _putIn(name, parent);
      _openCategory(name);
    });
    _save();
  }

  Future<void> _showTaskDetails(Task task) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (ctx, update) => FractionallySizedBox(
        heightFactor: 0.82,
        child: _details(
          _tasks.firstWhere((t) => t.id == task.id, orElse: () => task),
          refresh: () {
            if (ctx.mounted) update(() {});
          },
        ),
      ),
    ),
  );

  Widget _details(Task task, {VoidCallback? refresh}) {
    final colors = Theme.of(context).colorScheme;
    final completed = task.subtasks.where((s) => s.done).length;
    return PoulList(
      padding: const EdgeInsets.all(22),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                task.title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              onPressed: () async {
                await _openEditor(task);
                if (mounted) refresh?.call();
              },
              tooltip: 'Modifier',
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              onPressed: () {
                if (refresh != null) {
                  Navigator.of(context).pop();
                } else {
                  setState(() => _selectedTask = null);
                }
              },
              tooltip: 'Fermer',
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            Chip(label: Text(task.list)),
            Chip(
              label: Text(
                task.priority ? 'Priorité : importante' : 'Priorité : normale',
              ),
            ),
            Chip(
              label: Text(
                'Répétition : ${task.recurrence == 'custom' ? task.recurrenceRule?.label ?? 'Personnalisée' : recurrenceLabels[task.recurrence]}',
              ),
            ),
            for (final minutes in task.reminders)
              Chip(
                label: Text(
                  minutes == 0
                      ? 'Rappel à l’échéance'
                      : 'Rappel : ${reminderLabel(minutes)}',
                ),
              ),
            for (final tag in task.tags)
              ActionChip(
                label: Text('#$tag'),
                onPressed: () => setState(() => _search = tag),
              ),
            if (task.snoozedUntil != null)
              Chip(
                label: Text(
                  'Rappel reporté : ${formatDeadline(task.snoozedUntil!, true)}',
                ),
              ),
            if (task.location.isNotEmpty)
              Chip(
                avatar: const Icon(Icons.place_outlined, size: 16),
                label: Text(task.location),
              ),
            if (task.dueDate != null)
              Chip(label: Text(formatDeadline(task.dueDate!, task.hasDueTime))),
            if (overdueLabel(task, DateTime.now()) case final label?)
              Chip(
                avatar: const Icon(Icons.warning_amber_rounded, size: 18),
                label: Text('En retard : $label'),
                backgroundColor: colors.errorContainer,
                labelStyle: TextStyle(color: colors.onErrorContainer),
              ),
          ],
        ),
        if (!task.done)
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.snooze),
                label: const Text('Me rappeler dans 10 minutes'),
                onPressed: () {
                  _change(
                    task.copyWith(
                      snoozedUntil: DateTime.now().add(
                        const Duration(minutes: 10),
                      ),
                    ),
                  );
                  refresh?.call();
                },
              ),
              if (task.recurrence != 'none') ...[
                TextButton(
                  onPressed: () {
                    _change(skipOccurrence(task));
                    refresh?.call();
                  },
                  child: const Text('Ignorer cette occurrence'),
                ),
                TextButton(
                  onPressed: () async {
                    await _moveOccurrence(task);
                    refresh?.call();
                  },
                  child: const Text('Déplacer cette occurrence'),
                ),
              ],
            ],
          ),
        const SizedBox(height: 18),
        Row(
          children: [
            Text('Sous-tâches', style: Theme.of(context).textTheme.titleMedium),
            const Spacer(),
            Text(
              '$completed/${task.subtasks.length}',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            IconButton(
              tooltip: 'Ajouter une sous-tâche',
              onPressed: () => _addSubtask(task, refresh),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        // Checked subtasks keep their place: order only changes on request.
        // Long press (touch or mouse) picks a row up, with a haptic tick.
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderStart: (_) => HapticFeedback.mediumImpact(),
          onReorderItem: (from, to) => _moveSubtask(task, from, to, refresh),
          children: [
            for (final (index, sub) in task.subtasks.indexed)
              ReorderableDelayedDragStartListener(
                key: ValueKey('subtask_${sub.id}'),
                index: index,
                enabled: task.subtasks.length > 1,
                child: Row(
                  children: [
                    Checkbox(
                      value: sub.done,
                      onChanged: (value) =>
                          _toggleSubtask(task, sub, value ?? false, refresh),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () =>
                            _toggleSubtask(task, sub, !sub.done, refresh),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            sub.title,
                            style: TextStyle(
                              decoration: sub.done
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Options de la sous-tâche',
                      icon: const Icon(Icons.more_vert, size: 18),
                      onSelected: (action) => switch (action) {
                        'rename' => _renameSubtask(task, sub, refresh),
                        'up' => _moveSubtask(task, index, index - 1, refresh),
                        'down' => _moveSubtask(task, index, index + 1, refresh),
                        _ => _deleteSubtask(task, sub, refresh),
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'rename',
                          child: Text('Renommer'),
                        ),
                        PopupMenuItem(
                          value: 'up',
                          enabled: index > 0,
                          child: const Text('Monter'),
                        ),
                        PopupMenuItem(
                          value: 'down',
                          enabled: index < task.subtasks.length - 1,
                          child: const Text('Descendre'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            'Supprimer',
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (task.subtasks.isEmpty)
          Text(
            'Aucune sous-tâche pour le moment.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        const SizedBox(height: 18),
        Text('Notes', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('notes_${task.id}'),
          initialValue: task.notes,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(hintText: 'Ajouter des notes…'),
          onChanged: (value) => _change(
            _tasks.firstWhere((t) => t.id == task.id).copyWith(notes: value),
          ),
        ),
        Attachments(
          key: ValueKey('${task.id}-${task.attachmentCycle}'),
          taskId: task.id,
          cloud: switch (_cloud) {
            final SupabaseCloud cloud => cloud,
            _ => null,
          },
          available: widget.account == null,
          synchronize: () => _syncCloud(),
          done: task.done,
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () async {
            await _openEditor(task);
            if (mounted) refresh?.call();
          },
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Modifier la tâche'),
        ),
      ],
    );
  }

  void _toggleSubtask(
    Task task,
    Subtask sub,
    bool done,
    VoidCallback? refresh,
  ) {
    final latest = _tasks.firstWhere(
      (t) => t.id == task.id,
      orElse: () => task,
    );
    _change(
      latest.copyWith(
        subtasks: latest.subtasks
            .map(
              (s) => s.id == sub.id
                  ? Subtask(id: s.id, title: s.title, done: done)
                  : s,
            )
            .toList(),
      ),
    );
    refresh?.call();
  }

  void _deleteSubtask(Task task, Subtask sub, VoidCallback? refresh) {
    final latest = _tasks.firstWhere(
      (t) => t.id == task.id,
      orElse: () => task,
    );
    _change(
      latest.copyWith(
        subtasks: latest.subtasks.where((s) => s.id != sub.id).toList(),
      ),
    );
    refresh?.call();
  }

  void _moveSubtask(Task task, int from, int to, VoidCallback? refresh) {
    final latest = _tasks.firstWhere(
      (t) => t.id == task.id,
      orElse: () => task,
    );
    final moved = moveSubtask(latest, from, to);
    if (identical(moved, latest)) return;
    _change(moved);
    refresh?.call();
  }

  Future<void> _renameSubtask(
    Task task,
    Subtask sub,
    VoidCallback? refresh,
  ) async {
    if (!_canEdit) return;
    // Escape (Linux) and back (Android) dismiss the dialog with null.
    final title = await showDialog<String>(
      context: context,
      builder: (_) => _SubtaskTitleDialog(
        initial: sub.title,
        heading: 'Renommer la sous-tâche',
        action: 'Renommer',
      ),
    );
    if (title == null || !mounted) return;
    final latest = _tasks.firstWhere(
      (t) => t.id == task.id,
      orElse: () => task,
    );
    final renamed = renameSubtask(latest, sub.id, title);
    if (identical(renamed, latest)) return;
    _change(renamed);
    refresh?.call();
  }

  Future<void> _addSubtask(Task task, VoidCallback? refresh) async {
    if (!_canEdit) return;
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _SubtaskTitleDialog(
        initial: '',
        heading: 'Ajouter une sous-tâche',
        action: 'Ajouter',
      ),
    );
    if (title == null || title.isEmpty) return;
    final latest = _tasks.firstWhere((t) => t.id == task.id);
    _change(
      latest.copyWith(
        subtasks: [
          ...latest.subtasks,
          Subtask(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            title: title,
          ),
        ],
      ),
    );
    refresh?.call();
  }

  Widget _statistics() {
    final total = _tasks.length;
    final done = _tasks.where((t) => t.done).length;
    final progress = total == 0 ? 0.0 : done / total;
    final late = _tasks
        .where((t) => (daysUntil(t, DateTime.now()) ?? 0) < 0 && !t.done)
        .length;
    return PoulList(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
      children: [
        Text(
          '$done tâche${done > 1 ? 's' : ''} terminée${done > 1 ? 's' : ''} sur $total',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: progress,
          minHeight: 14,
          borderRadius: BorderRadius.circular(14),
        ),
        const SizedBox(height: 8),
        Text(
          [
            '${(progress * 100).round()} % de progression',
            if (late > 0) '$late en retard',
          ].join(', '),
        ),
        const PoulSection('Par catégorie'),
        for (final (category: p, :inside) in orderedCategories(
          _projects,
          _projectParents,
        ))
          () {
            final tasks = _tasks.where((t) => _isIn(t, p));
            return _indented(
              inside,
              PoulRow(
                title: p,
                subject: projectColor(p, _projectColors),
                leading: const Icon(Icons.label_outline),
                subtitle:
                    '${tasks.where((t) => t.done).length}/${tasks.length} terminées',
                onTap: () => setState(() => _openCategory(p)),
              ),
            );
          }(),
      ],
    );
  }

  Widget _settingsGroup(String heading, List<Widget> items) =>
      PoulGroup(title: heading, children: items);

  Future<void> _changeDefaultProject(String project) async {
    if (!_projects.contains(project)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString(_defaultProjectKey, project);
      if (mounted && saved) setState(() => _defaultProject = project);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Catégorie par défaut non enregistrée : $error'),
          ),
        );
      }
    }
  }

  Future<void> _chooseDefaultProject() async {
    if (_projects.isEmpty) return;
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Choisir la catégorie par défaut'),
        children: [
          for (final (category: project, :inside) in orderedCategories(
            _projects,
            _projectParents,
          ))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, project),
              child: Row(
                children: [
                  if (inside) const SizedBox(width: 24),
                  Icon(
                    resolveInitialProject(
                              _projects,
                              preferredProject: _preferredProject,
                            ) ==
                            project
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(project)),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null && mounted) await _changeDefaultProject(chosen);
  }

  Widget _supabaseGroup(bool connected) => _settingsGroup('PoulApp Cloud', [
    ListTile(
      leading: Icon(
        connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
      ),
      title: Text(connected ? 'Compte connecté' : 'Compte non connecté'),
      subtitle: Text(_cloudStatus),
    ),
    if (!connected)
      ListTile(
        leading: const Icon(Icons.login),
        title: const Text('Se connecter'),
        subtitle: const Text('Cloud PoulApp privé ou instance personnelle'),
        onTap: _connectCloud,
      ),
    if (connected) ...[
      const ListTile(
        leading: Icon(Icons.autorenew),
        title: Text('Synchronisation automatique'),
        subtitle: Text(
          'Après chaque modification, à la reprise de '
          'l’application et environ chaque minute quand elle est ouverte.',
        ),
      ),
      ListTile(
        leading: const Icon(Icons.sync),
        title: Text(
          _cloudSyncing
              ? 'Synchronisation en cours…'
              : 'Synchroniser maintenant',
        ),
        subtitle: const Text('Action manuelle facultative'),
        onTap: _cloudSyncing ? null : () => _syncCloud(),
      ),
      ListTile(
        leading: const Icon(Icons.logout),
        title: const Text('Déconnecter PoulApp Cloud'),
        onTap: _disconnectCloud,
      ),
    ],
  ]);

  /// The common account: its page is the same in every app.
  Widget _accountGroup(PoulAccount account, bool connected) => _settingsGroup(
    'Mon compte',
    [
      ListTile(
        leading: connected
            ? PersonPoulpe(account.poulpe, size: 34)
            : const Icon(Icons.account_circle_outlined),
        title: Text(connected ? account.name : 'Compte PoulApp'),
        subtitle: Text(
          connected
              ? 'Le même dans toutes les applis PoulApp'
              : 'Pour retrouver tes tâches sur tous tes appareils',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => AccountPage.open(context, account, PoulApp.points),
      ),
      if (connected)
        ListTile(
          leading: Icon(_cloudSyncing ? Icons.sync : Icons.cloud_done_outlined),
          title: Text(
            _cloudSyncing
                ? 'Synchronisation en cours…'
                : 'Synchroniser maintenant',
          ),
          subtitle: Text(_cloudStatus),
          onTap: _cloudSyncing ? null : () => _syncCloud(),
        ),
    ],
  );

  Widget _settingsContent() {
    final connected = _cloud?.signedIn == true;
    final colors = Theme.of(context).colorScheme;
    return PoulList(
      padding: const EdgeInsets.only(top: 6, bottom: 32),
      children: [
        _settingsGroup('À propos', [
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('PoulPoints'),
            subtitle: const Text(
              'Version $poulpointsVersion (build $poulpointsBuild)',
            ),
          ),
          const ListTile(
            leading: Icon(Icons.code),
            title: Text('PoulApp · logiciel libre'),
            subtitle: Text('Licence MIT'),
          ),
        ]),
        if (widget.account case final account?)
          _accountGroup(account, connected)
        else
          _supabaseGroup(connected),
        _settingsGroup('Rappels et widgets', [
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Activer les notifications'),
            subtitle: Text(_integrationStatus),
            onTap: _configureReminders,
          ),
          ListTile(
            title: const Text('Autoriser les horaires précis sur Android'),
            subtitle: const Text(
              'Sans cette autorisation, Android peut retarder les rappels pour économiser la batterie.',
            ),
            onTap: () => _configureReminders(exact: true),
          ),
          const ListTile(
            title: Text('Widgets Android et bureau KDE'),
            subtitle: Text(
              'Ajoutez PoulPoints dans les widgets du téléphone ou du bureau. Sur Android, cocher valide sans ouvrir PoulPoints. Sur KDE, l’application enregistre la validation. Les données cloud sont actualisées lorsque l’application est ouverte.',
            ),
          ),
        ]),
        _settingsGroup('Sauvegardes', [
          ListTile(
            leading: const Icon(Icons.content_copy_outlined),
            title: const Text('Copier une sauvegarde JSON'),
            onTap: _exportBackup,
          ),
          ListTile(
            leading: const Icon(Icons.restore_outlined),
            title: const Text('Restaurer la version précédente'),
            onTap: _restorePrevious,
          ),
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('Importer une sauvegarde JSON'),
            onTap: _importBackup,
          ),
        ]),
        if (widget.account == null)
          _settingsGroup('Ancien serveur expérimental', [
            ListTile(
              leading: const Icon(Icons.cloud_sync_outlined),
              title: const Text('Synchroniser avec l’ancien serveur'),
              enabled: !connected && !_syncing,
              onTap: connected || _syncing ? null : _syncNow,
            ),
            ListTile(
              leading: const Icon(Icons.settings_ethernet),
              title: const Text('Configurer l’ancien serveur'),
              enabled: !connected,
              onTap: connected ? null : _syncSettings,
            ),
          ]),
        _settingsGroup('Organisation', [
          ListTile(
            leading: const Icon(Icons.label_outline),
            title: const Text('Catégorie par défaut'),
            subtitle: Text(
              'Actuelle : ${resolveInitialProject(_projects, preferredProject: _preferredProject)}. '
              'Utilisée pour les tâches créées depuis les vues générales.',
            ),
            trailing: const Icon(Icons.chevron_right),
            enabled: _projects.isNotEmpty,
            onTap: _projects.isEmpty ? null : _chooseDefaultProject,
          ),
        ]),
        _settingsGroup('Apparence', [
          ListTile(
            leading: const Icon(Icons.calendar_month),
            title: const Text('Premier jour de la semaine'),
            trailing: DropdownButton<bool>(
              value: widget.monday,
              items: const [
                DropdownMenuItem(value: true, child: Text('Lundi')),
                DropdownMenuItem(value: false, child: Text('Dimanche')),
              ],
              onChanged: (value) {
                if (value != null) widget.onFirstDayChanged?.call(value);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Thème'),
            trailing: DropdownButton<ThemeMode>(
              value: widget.themeMode,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(
                  value: ThemeMode.system,
                  child: Text('Système'),
                ),
                DropdownMenuItem(value: ThemeMode.light, child: Text('Clair')),
                DropdownMenuItem(value: ThemeMode.dark, child: Text('Sombre')),
              ],
              onChanged: (value) {
                if (value != null) widget.onThemeModeChanged(value);
              },
            ),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            widget.account == null
                ? 'La synchronisation est active uniquement lorsque '
                      'PoulPoints est ouvert et que le compte est connecté. '
                      'Les données restent disponibles hors ligne.'
                : 'Tes tâches sont chiffrées avant de quitter l’appareil, et '
                      'restent disponibles hors ligne.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  static const _today = 'Aujourd’hui';
  static const _coming = 'Toutes';
  static const _projectsHub = 'Catégories';

  /// Which of the four tabs shows the current view.
  int get _tab => _showStats
      ? 3
      : switch (_selection) {
          _today => 0,
          _coming => 1,
          _ => 2,
        };

  static const _tabs = [
    NavigationDestination(
      icon: Icon(Icons.check_circle_outline),
      label: _today,
    ),
    NavigationDestination(
      icon: Icon(Icons.upcoming_outlined),
      label: 'À venir',
    ),
    NavigationDestination(icon: Icon(Icons.label_outline), label: _projectsHub),
    NavigationDestination(icon: Icon(Icons.bar_chart_rounded), label: 'Bilan'),
  ];

  void _openTab(int index) => switch (index) {
    0 => _select(_today),
    1 => _select(_coming),
    2 => _select(_projectsHub),
    _ => _openStats(),
  };

  void _select(String name) => setState(() {
    _selection = name;
    _category = null;
    _showStats = false;
    _showSettings = false;
    _selectedTask = null;
    _search = '';
    _searching = false;
  });

  /// Inside « Catégories ».
  void _openCategory(String name) {
    _select(_projectsHub);
    _category = name;
  }

  void _openStats() => setState(() {
    _showStats = true;
    _showSettings = false;
    _selectedTask = null;
    _searching = false;
  });

  void _openSettings() => setState(() {
    _showSettings = true;
    _selectedTask = null;
    _searching = false;
  });

  /// Inside a category or the settings, « retour » goes back up one level.
  bool get _canGoUp =>
      _showSettings ||
      _searching ||
      (_tab == 2 && (_category != null || _selection != _projectsHub));

  void _goUp() => setState(() {
    if (_searching) {
      _searching = false;
      _search = '';
    } else if (_showSettings) {
      _showSettings = false;
    } else {
      _selection = _projectsHub;
      _category = null;
    }
  });

  List<TaskSection> get _sections {
    final now = DateTime.now();
    if (_search.isEmpty && !_searching) {
      if (_selection == _today) return todaySections(_tasks, now);
      if (_selection == _coming) return comingSections(_tasks, now);
    }
    final found = _visibleTasks;
    return [if (found.isNotEmpty) TaskSection(null, found)];
  }

  Widget _taskRow(Task task, {required bool isWide, bool showDay = true}) {
    final colors = Theme.of(context).colorScheme;
    final overdue = overdueLabel(task, DateTime.now());
    return PoulRow(
      key: ValueKey('task-${task.id}'),
      title: task.title,
      subtitle: taskSubtitle(task, DateTime.now(), showDay: showDay),
      subject: projectColor(task.list, _projectColors),
      done: task.done,
      checkLabel: 'Terminer « ${task.title} »',
      onChecked: (v) => _change(completeTask(task, v)),
      onTap: () => isWide
          ? setState(() => _selectedTask = task)
          : _showTaskDetails(task),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (overdue != null)
            Tooltip(
              message: 'Échéance dépassée',
              child: Text(
                overdue,
                key: ValueKey('overdue-${task.id}'),
                style: TextStyle(
                  color: colors.error,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          IconButton(
            tooltip: 'Marquer comme importante',
            visualDensity: VisualDensity.compact,
            icon: Stack(
              alignment: Alignment.center,
              children: [
                if (task.priority)
                  const Icon(Icons.star_rounded, color: PoulColors.yellow),
                const Icon(Icons.star_border_rounded),
              ],
            ),
            onPressed: () => _change(task.copyWith(priority: !task.priority)),
          ),
          PopupMenuButton<String>(
            tooltip: 'Options',
            onSelected: (value) {
              if (value == 'edit') _openEditor(task);
              if (value == 'delete') _delete(task);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'edit', child: Text('Modifier')),
              PopupMenuItem(value: 'delete', child: Text('Supprimer')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _taskList({required bool isWide}) {
    final sections = _sections;
    if (sections.isEmpty) {
      return _Empty(
        text: _searching || _search.isNotEmpty
            ? 'Aucune tâche trouvée'
            : _selection == _today
            ? 'Rien pour aujourd’hui'
            : 'Rien à afficher ici',
        hint: _searching || _search.isNotEmpty
            ? 'Essaie un autre mot.'
            : 'Ajoute une tâche avec le bouton +',
      );
    }
    final rows = <Widget Function()>[
      for (final section in sections) ...[
        if (section.title != null)
          () => PoulSection(
            section.title!,
            trailing: Text(
              '${section.tasks.length} tâche${section.tasks.length > 1 ? 's' : ''}',
            ),
          ),
        for (final task in section.tasks)
          () => _taskRow(
            task,
            isWide: isWide,
            showDay: !const {
              _today,
              'Demain',
            }.contains(section.title ?? _selection),
          ),
      ],
    ];
    return PoulList.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 110),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index](),
    );
  }

  /// Above the page when the same task changed on two devices.
  Widget? get _choice => _cloudChoice && !_cloudSyncing
      ? MaterialBanner(
          content: const Text('Une tâche a changé sur deux appareils.'),
          leading: const Icon(Icons.call_split),
          actions: [
            TextButton(
              onPressed: () => _syncCloud(),
              child: const Text('Choisir'),
            ),
          ],
        )
      : null;

  /// A sub-category, under the category it is in.
  static Widget _indented(bool inside, Widget row) => inside
      ? Padding(
          padding: const EdgeInsetsDirectional.only(start: 24),
          child: row,
        )
      : row;

  /// « Catégories »: the lists that have no tab of their own.
  Widget _projectsPage() {
    final open = _tasks.where((t) => !t.done);
    Widget row(String name, IconData icon, int count, {bool project = false}) =>
        PoulRow(
          title: name,
          subtitle: name == 'Terminées' ? null : countLabel(count),
          subject: project ? projectColor(name, _projectColors) : null,
          leading: Icon(icon),
          onTap: () =>
              project ? setState(() => _openCategory(name)) : _select(name),
          trailing: project
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_projectParents.containsKey(name))
                      IconButton(
                        tooltip: 'Ajouter une sous-catégorie',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.add, size: 22),
                        onPressed: () => _createProject(name),
                      ),
                    IconButton(
                      tooltip: 'Modifier cette catégorie',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.palette,
                        size: 22,
                        color: projectColor(name, _projectColors),
                      ),
                      onPressed: () => _editProject(name),
                    ),
                    IconButton(
                      tooltip: 'Supprimer cette catégorie',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline, size: 20),
                      onPressed: () => _deleteProject(name),
                    ),
                  ],
                )
              : const Icon(Icons.chevron_right),
        );
    return PoulList(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 110),
      children: [
        row(
          'Importantes',
          Icons.star_border_rounded,
          open.where((t) => t.priority).length,
        ),
        row('Terminées', Icons.check_circle_outline, 0),
        const PoulSection('Mes catégories'),
        for (final (category: name, :inside) in orderedCategories(
          _projects,
          _projectParents,
        ))
          _indented(
            inside,
            row(
              name,
              Icons.label_outline,
              open.where((t) => _isIn(t, name)).length,
              project: true,
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _createProject,
          icon: const Icon(Icons.add),
          label: const Text('Nouvelle catégorie'),
        ),
      ],
    );
  }

  String get _title => _showSettings
      ? 'Paramètres'
      : _showStats
      ? 'Bilan'
      : _searching
      ? 'Rechercher'
      : _selection == _coming
      ? 'À venir'
      : _category ?? _selection;

  String get _subtitle {
    final open = _tasks.where((t) => !t.done).toList();
    if (_showSettings) return 'Compte, sauvegardes et préférences';
    if (_showStats) return 'Ta progression en un coup d’œil';
    if (_searching) return 'Titre ou étiquette';
    final now = DateTime.now();
    if (_category != null) return countLabel(_visibleTasks.length);
    return switch (_selection) {
      _today => countLabel(
        open.where((t) => (daysUntil(t, now) ?? 1) <= 0).length,
        _tasks.where((t) => finishedToday(t, now)).length,
      ),
      _projectsHub =>
        '${_projects.length} catégorie${_projects.length > 1 ? 's' : ''}',
      'Terminées' => () {
        final done = _tasks.length - open.length;
        return '$done tâche${done > 1 ? 's' : ''} terminée${done > 1 ? 's' : ''}';
      }(),
      _coming => countLabel(open.length),
      _ => countLabel(_visibleTasks.length),
    };
  }

  PreferredSizeWidget _header({required bool isWide}) => PoulHeader(
    app: PoulApp.points,
    title: _title,
    subtitle: _loaded ? _subtitle : null,
    compact: isWide,
    textScale: MediaQuery.textScalerOf(context).scale(1),
    onFamily: () => FamilyPage.open(context, PoulApp.points),
    look: switch (widget.account) {
      final account? when account.signedIn => account.poulpe,
      _ => null,
    },
    onAccount: switch (widget.account) {
      final account? => () => AccountPage.open(
        context,
        account,
        PoulApp.points,
      ),
      null => null,
    },
    trailing: _canGoUp
        ? IconButton(
            tooltip: 'Retour',
            icon: Icon(_searching ? Icons.close : Icons.arrow_back),
            onPressed: _goUp,
          )
        : null,
    actions: [
      if (_loaded && !_showSettings && !_showStats)
        IconButton(
          tooltip: 'Rechercher',
          icon: const Icon(Icons.search),
          onPressed: () => setState(() {
            _searching = !_searching;
            _search = '';
          }),
        ),
      if (_loaded)
        IconButton(
          tooltip: 'Paramètres',
          icon: const Icon(Icons.settings_outlined),
          onPressed: _openSettings,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final isWide = isPoulWide(context);
    if (!_loaded) {
      return PoulScaffold(
        appBar: _header(isWide: isWide),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _loadError == null
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
          ),
        ),
      );
    }

    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: PoulAbove(
          above: [
            ?_choice,
            if (_searching && !_showStats && !_showSettings)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Rechercher une tâche…',
                  ),
                  onChanged: (value) => setState(() => _search = value),
                ),
              ),
          ],
          child: _showSettings
              ? _settingsContent()
              : _showStats
              ? _statistics()
              : _selection == _projectsHub && _category == null && !_searching
              ? _projectsPage()
              : _taskList(isWide: isWide),
        ),
      ),
    );

    final state = _saveError == null && _saving == 0 && !_syncing
        ? null
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _saveError ??
                      (_syncing
                          ? 'Synchronisation en cours…'
                          : 'Enregistrement en cours…'),
                ),
                if (_saveError != null)
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: _save,
                        child: const Text('Réessayer la sauvegarde'),
                      ),
                      TextButton(
                        onPressed: _exportBackup,
                        child: const Text('Copier une sauvegarde'),
                      ),
                    ],
                  ),
              ],
            ),
          );

    return PopScope(
      canPop: !_canGoUp,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goUp();
      },
      child: PoulScaffold(
        appBar: _header(isWide: isWide),
        bottomNavigationBar: isWide
            ? (state == null ? null : SafeArea(child: state))
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // A quick save must not make the screen jump.
                  if (_saveError != null || _syncing) ?state,
                  PoulNavBar(
                    selectedIndex: _tab,
                    onSelected: _openTab,
                    destinations: _tabs,
                  ),
                ],
              ),
        body: AbsorbPointer(
          absorbing: _syncing,
          child: isWide
              ? PoulNavRail(
                  selectedIndex: _tab,
                  onSelected: _openTab,
                  destinations: _tabs,
                  child: Row(
                    children: [
                      Expanded(child: SafeArea(top: false, child: content)),
                      if (_selectedTask != null &&
                          !_showStats &&
                          !_showSettings) ...[
                        const VerticalDivider(width: 1),
                        SizedBox(
                          width: 360,
                          child: SafeArea(
                            top: false,
                            child: _details(_selectedTask!),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              : SafeArea(top: false, bottom: false, child: content),
        ),
        floatingActionButton: _showSettings
            ? null
            : FloatingActionButton(
                onPressed: () => _openEditor(),
                tooltip: 'Nouvelle tâche',
                child: const Icon(Icons.add),
              ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text, required this.hint});
  final String text, hint;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Poulpe(PoulApp.points, size: 120),
          const SizedBox(height: 14),
          Text(text, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Owns its controller so the closing animation never sees a disposed one.
class _SubtaskTitleDialog extends StatefulWidget {
  const _SubtaskTitleDialog({
    required this.initial,
    required this.heading,
    required this.action,
  });
  final String initial;
  final String heading;
  final String action;
  @override
  State<_SubtaskTitleDialog> createState() => _SubtaskTitleDialogState();
}

class _SubtaskTitleDialogState extends State<_SubtaskTitleDialog> {
  late final controller = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  String? error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    final clean = cleanSubtaskTitle(controller.text);
    if (clean == null) {
      setState(() => error = 'L’intitulé ne peut pas être vide.');
    } else {
      Navigator.pop(context, clean);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.heading),
    content: TextField(
      autofocus: true,
      controller: controller,
      decoration: InputDecoration(labelText: 'Sous-tâche', errorText: error),
      onSubmitted: (_) => submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: submit, child: Text(widget.action)),
    ],
  );
}
