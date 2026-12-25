import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/clock.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/ui/look.dart';
import 'package:holdwell/ui/words.dart';

import 'contract.dart';

/// Every sentence the web page says too, by its name there.
Map<String, String> sentences(Say s) => {
  'other': s.other,
  'pickWhat': s.pickWhat,
  'anyone': s.anyone,
  'withWhom': s.withWhom,
  'whichDay': s.whichDay,
  'how': s.how,
  'howFree': s.howFree,
  'howPaid': s.howPaid('{0}'),
  'howBack': s.howBack('{0}'),
  'noDeposit': s.noDeposit,
  'deposit': s.deposit('{0}'),
  'takeKey': s.takeKey('{0}', '{1}'),
  'noKey': s.noKey('{0}'),
  'noServices': s.noServices,
  'closedDay': s.closedDay,
  'allGone': s.allGone,
  'nextFree': s.nextFree('{0}'),
  'myKeys': s.myKeys,
  'noMine': s.noMine,
  'back': s.back,
  'heldFor': s.heldFor,
  'tied': s.tied,
  'tiedFree': s.tiedFree,
  'yourName': s.yourName,
  'phone': s.phone,
  'optional': s.optional,
  'payThere': s.payThere,
  'payNow': s.payNow,
  'leave': s.leave('{0}'),
  'keep': s.keep,
  'putBack': s.putBack,
  'pretend': s.pretend,
  'yours': s.yours('{0}'),
  'seeYou': s.seeYou('{0}', '{1}'),
  'untilWhen': s.untilWhen('{0}'),
  'untilPast': s.untilPast,
  'untilNone': s.untilNone,
  'takeAnother': s.takeAnother,
  'hangBack': s.hangBack,
  'sure': s.sure('{0}'),
  'sureLate': s.sureLate('{0}'),
  'sureNone': s.sureNone,
  'keepIt': s.keepIt,
  'handedBack': s.handedBack,
  'depositBack': s.depositBack('{0}'),
  'depositKept': s.depositKept('{0}'),
  'past': s.past,
  'byShop': s.byShop,
  'paid': s.paid('{0}'),
  'loading': s.loading,
  'oops': s.oops,
  'again': s.again,
  'language': s.language,
};

void main() {
  final cairo = Clock('Africa/Cairo');
  for (final lang in Lang.values) {
    group('like the web page, ${lang.name}:', () {
      final c = contract('words')[lang.name] as Map<String, dynamic>;
      final say = Say.of(lang), f = Format(lang, cairo);
      List<List<dynamic>> rows(String k) => (c[k] as List).cast<List<dynamic>>();
      String plain(String s) => s.replaceAll('\u00a0', ' ');

      test('sentences', () {
        final web = {...c['sentences'] as Map<String, dynamic>};
        expect(say.keysLeft(7), (web.remove('keysLeft') as String).replaceFirst('{0}', '7'));
        expect(say.keysLeft(1), c['oneKeyLeft']);
        expect(sentences(say), web);
      });
      test('every problem', () => expect({for (final e in say.problems.entries) e.key.code: e.value}, c['problems']));
      test('money, lengths and hours', () {
        for (final r in rows('money')) {
          expect(f.money(r[0] as int), r[1]);
        }
        for (final r in rows('lengths')) {
          expect(f.length(r[0] as int), r[1]);
        }
        for (final r in rows('hours')) {
          expect(f.hours(r[0] as int), r[1]);
        }
      });
      test('days and times', () {
        for (final (i, r) in rows('weekdays').indexed) {
          expect([f.shortWeekday(DateTime.utc(2027, 1, 10 + i)), f.longWeekday(DateTime.utc(2027, 1, 10 + i))], r);
        }
        for (final r in rows('days')) {
          expect(f.day(cairo.instant(day(r[0]), 720)!), r[1]);
        }
        for (final r in rows('until')) {
          final at = cairo.instant(DateTime.utc(2027, 1, 12 + (r[0] as int)), r[1] as int)!;
          expect(plain(f.until(at, now: cairo.instant(DateTime.utc(2027, 1, 12), 720)!)), r[2]);
        }
        for (final r in rows('times')) {
          final at = cairo.instant(DateTime.utc(2027, 1, 12), r[0] as int)!;
          expect([plain(f.time(at)), plain(f.when(at))], [r[1], r[2]]);
        }
      });
    });
  }

  test('it looks like the web page', () {
    final web = contract('look'), key = web['key'] as Map<String, dynamic>;
    String hex(Color c) => '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    expect({'wall': hex(wall), 'rail': hex(rail), 'ink': hex(ink), 'soft': hex(soft), 'line': hex(line), 'leaf': hex(leaf), 'bad': hex(bad)}, web['colors']);
    expect(File('android/app/src/main/res/values/colors.xml').readAsStringSync(), contains('>${hex(wall)}<'));
    expect([for (final t in tones) hex(t)], web['tones']);
    expect([keySize.width, keySize.height, keyRing, keyOutline], [key['width'], key['height'], key['ring'], key['outline']]);
  });
}
