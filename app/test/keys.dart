import 'dart:async';
import 'dart:math';

import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/repo.dart';
import 'package:holdwell/data/types.dart';
import 'package:holdwell/keep/notices.dart';

/// A booked key of the demo shop, for tests.
Booking key(
  DateTime start, {
  required DateTime made,
  String id = 'k1',
  Status status = Status.booked,
  Deposit deposit = Deposit.paid,
  int handBackHours = 24,
}) => Booking(
  id: id,
  serviceId: demoPage.services[1].id,
  personId: demoPage.people.first.id,
  start: start,
  end: start.add(const Duration(hours: 1)),
  status: status,
  deposit: deposit,
  price: 60000,
  depositAmount: deposit == Deposit.none ? 0 : 15000,
  handBackHours: handBackHours,
  holdUntil: null,
  name: 'Mariam Hassan',
  phone: '010 0555 0142',
  lang: Lang.en,
  madeAt: made,
);

/// A shop that says exactly what a test wants, and can be out of reach.
class ScriptedShop implements Repo {
  ScriptedShop({this.page = demoPage, this.rows = const [], this.who = 'mona'});
  ShopPage page;
  List<Booking> rows;
  String? who;

  /// Thrown until cleared.
  Object? pageError, mineError;

  /// Thrown by the next hand back, before or after the shop did it.
  Object? refuse, loseAnswer;
  Booking Function(Booking b)? decide;
  Completer<void>? holdMine, holdBack;
  DateTime? clock;
  final handed = <String>[], visible = <bool>[];
  void Function()? changed;
  int reads = 0;

  void cut([Object e = const Refused(Problem.offline)]) => pageError = mineError = e;
  void mend() => pageError = mineError = null;

  @override
  Future<ShopPage?> shop() async => pageError == null ? page : throw pageError!;
  @override
  Future<List<Busy>> busy(DateTime from, DateTime to) async => pageError == null ? const [] : throw pageError!;
  @override
  Future<List<Booking>> mine() async {
    reads++;
    if (who == null) return const [];
    if (mineError != null) throw mineError!;
    final now = rows, gate = holdMine;
    holdMine = null;
    await gate?.future;
    return now;
  }

  @override
  Future<Booking> handBack(String id) async {
    handed.add(id);
    final gate = holdBack;
    holdBack = null;
    await gate?.future;
    final no = refuse;
    refuse = null;
    if (no != null) throw no;
    final b = rows.firstWhere((b) => b.id == id);
    final after = decide?.call(b) ?? as(b, Status.handedBack, Deposit.returned);
    rows = [for (final r in rows) r.id == id ? after : r];
    final lost = loseAnswer;
    loseAnswer = null;
    return lost == null ? after : throw lost;
  }

  @override
  String? get customer => who;
  @override
  DateTime? get serverNow => clock;
  @override
  void Function() watch(void Function() f) {
    changed = f;
    return () => changed = null;
  }

  @override
  void setVisible(bool v) => visible.add(v);
  @override
  Future<Booking> hold(Ask ask) => throw UnimplementedError();
  @override
  Future<Booking> confirm(String id, String name, String phone) => throw UnimplementedError();
  @override
  Future<void> letGo(String id) => throw UnimplementedError();
  @override
  void dispose() {}
}

Booking as(Booking b, Status status, Deposit deposit) =>
    Booking.of({...b.toJson(), 'status': status.code, 'deposit_state': deposit.name});

/// A phone that remembers what was asked of it.
class FakeNotices implements Notices {
  final waits = <int, ({DateTime at, String title, String body})>{};
  final seen = <int>{};
  bool allow = true, openedByTap = false, say = true;
  int asks = 0, settings = 0, running = 0, most = 0;
  Object? fail;
  Completer<void>? slow;
  void Function()? tap;

  Future<void> _one() async {
    most = max(most, ++running);
    await Future<void>.delayed(Duration.zero);
    await slow?.future;
    running--;
    if (fail != null) throw fail!;
  }

  @override
  Future<bool> start(void Function() tapped) async {
    if (fail != null) throw fail!;
    tap = tapped;
    return openedByTap;
  }

  @override
  Future<bool> allowed() async => allow;
  @override
  Future<bool> ask() async {
    asks++;
    return allow = say;
  }

  @override
  Future<void> openSettings() async => settings++;
  @override
  Future<Set<int>> waiting() async => {...waits.keys};
  @override
  Future<Set<int>> shown() async => {...seen};
  @override
  Future<void> put(int id, DateTime at, {required String title, required String body, required String channel}) async {
    await _one();
    waits[id] = (at: at, title: title, body: body);
  }

  @override
  Future<void> remove(int id) async {
    await _one();
    waits.remove(id);
    seen.remove(id);
  }
}
