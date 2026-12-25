import 'package:holdwell/data/demo.dart';
import 'package:holdwell/data/types.dart';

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
