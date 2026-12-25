import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/demo_repo.dart';
import 'data/repo.dart';
import 'data/store.dart';
import 'data/supabase_repo.dart';
import 'data/types.dart';
import 'keep/notices.dart';
import 'keep/prefs.dart';
import 'keep/reminders.dart';
import 'ui/look.dart';
import 'ui/shell.dart';

const _supabaseUrl = String.fromEnvironment('HOLDWELL_URL');
const _supabaseKey = String.fromEnvironment('HOLDWELL_KEY');
const _shopSlug = String.fromEnvironment('HOLDWELL_SHOP', defaultValue: 'naseem');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Rubik'], await rootBundle.loadString('assets/OFL.txt'));
  });
  Repo? repo;
  if (!isDemoBuild(url: _supabaseUrl, key: _supabaseKey)) {
    repo = await SupabaseRepo.open(
      url: _supabaseUrl,
      publishableKey: _supabaseKey,
      slug: _shopSlug,
    );
  }
  runApp(Holdwell(repo: repo, notices: AndroidNotices()));
}

class Holdwell extends StatefulWidget {
  const Holdwell({super.key, this.repo, this.keep, this.now, this.notices});

  final Repo? repo;
  final KeepStore? keep;
  final DateTime Function()? now;

  /// Without it there are no reminders, and no switch for them.
  final Notices? notices;

  @override
  State<Holdwell> createState() => _HoldwellState();
}

class _HoldwellState extends State<Holdwell> {
  late final KeepStore _keep;
  late final Repo _repo;
  late final WallStore _store;
  late final Reminders _reminders;
  late final bool _ownsRepo;

  Lang _deviceLang() => [
    for (final l in WidgetsBinding.instance.platformDispatcher.locales)
      for (final ours in Lang.values)
        if (ours.name == l.languageCode) ours,
    Lang.en,
  ].first;

  @override
  void initState() {
    super.initState();
    _keep = widget.keep ?? PrefsKeepStore();
    _ownsRepo = widget.repo == null;
    _repo = widget.repo ??
        DemoRepo(
          now: widget.now,
          loadJson: _keep.readDemoJson,
          saveJson: _keep.saveDemoJson,
        );
    _store = WallStore(repo: _repo, keep: _keep, initialLang: _deviceLang(), now: widget.now);
    _reminders = Reminders(store: _store, keep: _keep, notices: widget.notices);
    unawaited(_store.start());
    unawaited(_reminders.start());
  }

  @override
  void dispose() {
    _reminders.dispose();
    _store.dispose();
    if (_ownsRepo) _repo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => MaterialApp(
        title: 'Holdwell',
        debugShowCheckedModeBanner: false,
        theme: look,
        locale: Locale(_store.lang.name),
        supportedLocales: [for (final l in Lang.values) Locale(l.name)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: AppShell(store: _store, reminders: _reminders),
      ),
    );
  }
}
