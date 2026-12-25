import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/ui/fob.dart';
import 'package:holdwell/ui/pull_key.dart';

typedef _Key = ({String id, int tone, String name});

void main() {
  const nadia = (id: 'nadia', tone: 0, name: 'Nadia');

  // Somebody else takes the key, or this phone does with another finger.
  for (final (how, left) in [('and leaves the hook empty', <_Key>[]), ('and hangs back later', <_Key>[nadia])]) {
    for (final pulled in [0, 30, 60]) {
      testWidgets('a key goes $how, under a finger that pulled it $pulled', (t) async {
        var gone = false;
        var taken = 0;
        late StateSetter change;
        final hook = GlobalKey();
        final rattle = RattleSignal();
        await t.pumpWidget(MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(builder: (_, set) {
              change = set;
              return ListView(
                children: [
                  PullKeySeat(
                    index: 0,
                    columns: 1,
                    label: '10:00',
                    keys: gone ? left : const [nadia],
                    primaryKey: gone ? null : nadia,
                    awayPersonId: gone ? nadia.id : null,
                    semanticLabel: 'Take 10:00',
                    noKeySemanticLabel: 'No key at 10:00',
                    hookKey: hook,
                    rattle: rattle,
                    fobWidth: 60,
                    onTake: (_, _) => taken++,
                  ),
                  const SizedBox(height: 2000),
                ],
              );
            }),
          ),
        ));
        await t.pumpAndSettle();
        final key = find.byType(PullKeySeat);

        final hung = t.getTopLeft(find.byType(KeyFob)).dy;
        final finger = await t.startGesture(t.getCenter(key));
        for (var i = 0; i < pulled; i += 10) {
          await finger.moveBy(const Offset(0, 10));
          await t.pump();
        }
        final before = taken;
        change(() => gone = true);
        await t.pump();
        await finger.moveBy(const Offset(0, 80));
        await finger.up();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(taken, before);

        change(() => gone = false);
        await t.pumpAndSettle();
        expect(t.getTopLeft(find.byType(KeyFob)).dy, hung, reason: "back on its hook");
        await t.tap(key);
        expect(taken, before + 1, reason: 'the next one can be taken');
      });
    }
  }
}
