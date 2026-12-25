// Films the real app at 60 pictures a second, without a camera:
//   FFMPEG=path/to/ffmpeg FOOTAGE=folder flutter test film/shoot.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/demo_repo.dart';
import 'package:holdwell/data/repo.dart';
import 'package:holdwell/data/store.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/prefs.dart';
import 'package:holdwell/main.dart';
import 'package:holdwell/ui/pull_key.dart';
import 'package:holdwell/ui/shell.dart';

import '../test/keys.dart' show FakeNotices, ScriptedShop;
import '../test/keys.dart' as fake show key;

final _env = Platform.environment;
final _open = DateTime.utc(2027, 1, 12, 9, 19);
const _whole = ValueKey('film');
const _frame = 1000000 / 60;

/// Writes every picture straight into a film, and where the finger was.
class Film {
  Film(this.t, this.name, this.ratio);
  final WidgetTester t;
  final String name;
  final double ratio;
  late final Process _ffmpeg;
  int n = 0;

  /// 0.5 is slow motion.
  double speed = 1;
  final marks = <String, int>{};
  final touches = <String, List<int>>{};
  final path = <List<int>>[];

  void mark(String what) => marks[what] = n;

  Future<void> roll() => t.runAsync(() async {
    final s = t.view.physicalSize / t.view.devicePixelRatio * ratio;
    _ffmpeg = await Process.start(_env['FFMPEG']!, [
      ...'-v error -y -f rawvideo -pix_fmt rgba'.split(' '),
      ...['-s', '${s.width.ceil()}x${s.height.ceil()}'],
      ...'-r 60 -i - -vf'.split(' '),
      'pad=ceil(iw/2)*2:ceil(ih/2)*2,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p',
      ...'-colorspace bt709 -color_primaries bt709 -color_trc bt709'.split(' '),
      ...'-c:v libx264 -preset fast -crf 12 -g 10'.split(' '),
      '${_env['FOOTAGE']}/$name.mp4',
    ]);
    _ffmpeg.stderr.transform(utf8.decoder).listen(stdout.write);
  });

  Future<void> shoot(int pictures) async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(_whole));
    for (var i = 0; i < pictures; i++) {
      await t.pump(Duration(microseconds: (_frame * speed).round()));
      await t.runAsync(() async {
        final im = await b.toImage(pixelRatio: ratio);
        final d = await im.toByteData();
        im.dispose();
        _ffmpeg.stdin.add(d!.buffer.asUint8List());
        if (n % 8 == 0) await _ffmpeg.stdin.flush();
      });
      n++;
    }
  }

  Future<void> tap(Finder f, String what) async {
    final at = t.getCenter(f);
    touches[what] = [n, at.dx.round(), at.dy.round()];
    final g = await t.startGesture(at);
    await shoot(6);
    await g.up();
  }

  /// Pulls something down, first against its weight.
  Future<void> pull(Finder f, double far, int pictures) async {
    final from = t.getCenter(f);
    final g = await t.startGesture(from);
    mark('pull');
    for (var i = 1; i <= pictures; i++) {
      final k = i / pictures;
      final at = from + Offset(math.sin(k * math.pi) * 5, far * (1 - math.pow(1 - k, 2.2)));
      await g.moveTo(at);
      path.add([n, at.dx.round(), at.dy.round()]);
      await shoot(1);
    }
    await g.up();
    mark('let go');
  }

  Future<void> done() => t.runAsync(() async {
    await _ffmpeg.stdin.close();
    if (await _ffmpeg.exitCode != 0) throw StateError('ffmpeg stopped');
    File(
      '${_env['FOOTAGE']}/$name.json',
    ).writeAsStringSync(jsonEncode({'frames': n, 'marks': marks, 'touches': touches, 'path': path}));
  });
}

void main() {
  setUpAll(() async => (FontLoader('Rubik')..addFont(rootBundle.load('assets/Rubik.ttf'))).load());

  Future<WallStore> start(WidgetTester t, {Repo? repo, Lang lang = Lang.en}) async {
    t.view
      ..devicePixelRatio = 3
      ..physicalSize = const Size(393, 852) * 3
      ..padding = const FakeViewPadding(top: 44 * 3, bottom: 20 * 3)
      ..viewPadding = const FakeViewPadding(top: 44 * 3, bottom: 20 * 3);
    t.platformDispatcher.localesTestValue = [Locale(lang.name)];
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    // The app's clock is the film's clock.
    final zero = t.binding.clock.now();
    DateTime now() => _open.add(t.binding.clock.now().difference(zero));
    await t.pumpWidget(
      RepaintBoundary(
        key: _whole,
        child: Holdwell(
          repo: repo ?? DemoRepo(now: now),
          keep: MemoryKeepStore(),
          now: now,
          notices: FakeNotices(),
        ),
      ),
    );
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 1));
    return t.widget<AppShell>(find.byType(AppShell)).store;
  }

  Future<void> pass(WidgetTester t, int ms) async {
    for (var i = 0; i < ms; i += 16) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  Finder key(String time) => find.byWidgetPredicate((w) => w is PullKeySeat && w.primaryKey != null && w.label == time);
  Finder day(String date) => find.descendant(of: find.byType(ListView), matching: find.text(date));

  Future<void> thursday(WidgetTester t, WallStore s, [String time = '3:00']) async {
    s.setDay(DateTime.utc(2027, 1, 14));
    await pass(t, 1800);
    // Its row in the middle of the phone, where a thumb would have it.
    final wall = t
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down),
              )
              .first,
        )
        .position;
    wall.jumpTo((wall.pixels + t.getCenter(key(time)).dy - 560).clamp(0, wall.maxScrollExtent));
    await pass(t, 200);
  }

  Future<void> booked(WidgetTester t, WallStore s) async {
    await thursday(t, s);
    await t.tap(key('3:00'));
    await pass(t, 1600);
    await s.confirm('Mariam Hassan', '');
    await pass(t, 2600);
  }

  void film(String name, Future<void> Function(WidgetTester t, Film f) act, {double ratio = 2.5}) => testWidgets(name, (t) async {
    debugDisableShadows = false;
    try {
      await act(t, Film(t, name, ratio));
    } finally {
      debugDisableShadows = true;
    }
  }, timeout: const Timeout(Duration(minutes: 9)));

  film('wall', (t, f) async {
    await start(t);
    await f.roll();
    await f.shoot(40);
    await f.tap(day('14'), 'thursday');
    await f.shoot(80);
    await f.tap(day('16'), 'saturday');
    await f.shoot(80);
    await f.done();
  });

  film('pull', (t, f) async {
    final s = await start(t);
    await thursday(t, s);
    await f.roll();
    await f.shoot(90);
    await f.pull(key('3:00'), 62, 44);
    await f.shoot(150);
    await f.done();
  }, ratio: 3);

  // The cord goes. Everything after the tap is slow.
  film('pay', (t, f) async {
    final s = await start(t);
    await thursday(t, s);
    await t.tap(key('3:00'));
    await pass(t, 1600);
    await t.enterText(find.byType(TextField).first, 'Mariam Hassan');
    FocusManager.instance.primaryFocus?.unfocus();
    await pass(t, 600);
    await f.roll();
    await f.shoot(190);
    await f.tap(find.byType(FilledButton), 'leave');
    f.mark('cut');
    f.speed = 0.4;
    await f.shoot(230);
    f.speed = 1;
    await f.shoot(80);
    await f.done();
  }, ratio: 3);

  film('back', (t, f) async {
    final s = await start(t);
    await booked(t, s);
    s.dismissSide();
    s.setTab(1);
    await pass(t, 900);
    await f.roll();
    await f.shoot(60);
    await f.tap(find.text('Hang it back'), 'ask');
    await f.shoot(36);
    await f.tap(find.widgetWithText(FilledButton, 'Hang it back'), 'hang');
    await f.shoot(130);
    await f.done();
  });

  // The shop is out of reach, and the keys are still there.
  film('signal', (t, f) async {
    final made = _open.subtract(const Duration(minutes: 20));
    final shop = ScriptedShop(
      rows: [
        fake.key(DateTime.utc(2027, 1, 14, 13), made: made),
        fake.key(DateTime.utc(2027, 1, 20, 9), made: made, id: 'k2'),
      ],
    );
    final s = await start(t, repo: shop);
    shop.cut();
    s.setTab(1);
    await pass(t, 1500);
    await f.roll();
    await f.shoot(150);
    await f.done();
  });

  film('arabic', (t, f) async {
    final s = await start(t, lang: Lang.ar);
    await thursday(t, s, '2:30');
    await f.roll();
    await f.shoot(30);
    await f.tap(key('2:30').first, 'take');
    await f.shoot(150);
    await f.done();
  });
}
