import 'types.dart';

/// The one door behind which both the demo and Supabase live.
abstract class Repo {
  Future<ShopPage?> shop();
  Future<List<Busy>> busy(DateTime from, DateTime to);
  Future<Booking> hold(Ask ask);
  Future<Booking> confirm(String id, String name, String phone);
  Future<void> letGo(String id);
  Future<Booking> handBack(String id);
  Future<List<Booking>> mine();

  /// Subscribes to changes from the server or another action. Returns an unsubscribe callback.
  void Function() watch(void Function() changed);

  /// Lets the repo pause periodic checks when the wall isn't visible.
  void setVisible(bool visible) {}

  void dispose() {}
}

/// Extra demo-only actions (never available on a real shop).
abstract class DemoControls {
  Future<Booking?> someoneElse();
  Future<void> reset();
}
