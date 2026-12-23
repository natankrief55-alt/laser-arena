import 'remote_config.dart';
import 'wallet.dart';

/// Extras that are bought in the store.
class Store {
  static bool get grenadesUnlocked => Wallet.owns('grenades');
  static const int grenadesPerLife = 3;
  static int get grenadesPrice => RC.grenadesPrice;
}
