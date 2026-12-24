import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/clock.dart';
import 'data/demo.dart';
import 'data/types.dart';
import 'ui/look.dart';
import 'ui/words.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Rubik'], await rootBundle.loadString('assets/OFL.txt'));
  });
  runApp(const Holdwell());
}

class Holdwell extends StatefulWidget {
  const Holdwell({super.key});
  @override
  State<Holdwell> createState() => _HoldwellState();
}

class _HoldwellState extends State<Holdwell> {
  /// The first of the phone's languages that the app speaks, until somebody picks one.
  Lang _lang = [
    for (final l in WidgetsBinding.instance.platformDispatcher.locales)
      for (final ours in Lang.values)
        if (ours.name == l.languageCode) ours,
    Lang.en,
  ].first;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Holdwell',
    debugShowCheckedModeBanner: false,
    theme: look,
    locale: Locale(_lang.name),
    supportedLocales: [for (final l in Lang.values) Locale(l.name)],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: FirstScreen(page: demoPage, lang: _lang, onLang: (l) => setState(() => _lang = l)),
  );
}

/// The shop's name on the wall. The keys come in the next phase.
class FirstScreen extends StatelessWidget {
  const FirstScreen({super.key, required this.page, required this.lang, required this.onLang});
  final ShopPage page;
  final Lang lang;
  final ValueChanged<Lang> onLang;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme, say = Say.of(lang), shop = page.shop;
    final format = Format(lang, Clock(shop.timezone));
    final paid = page.services.where((s) => s.deposit > 0).firstOrNull;
    final other = Lang.values.firstWhere((l) => l != lang);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: wall,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () => onLang(other),
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: EdgeInsets.zero, foregroundColor: ink, textStyle: text.titleMedium),
                      child: Text(say.other, locale: Locale(other.name)),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Semantics(header: true, child: Text(shop.name[lang], style: text.headlineLarge)),
                  const SizedBox(height: 4),
                  Text(shop.about[lang], style: text.bodyLarge),
                  const SizedBox(height: 40),
                  Text(say.how, style: text.titleMedium),
                  const SizedBox(height: 4),
                  Text(paid == null ? say.howFree : '${say.howPaid(format.money(paid.deposit))} ${say.howBack(format.hours(shop.handBackHours))}', style: text.bodyLarge),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
