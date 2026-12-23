import 'wallet.dart';

/// Extras that are bought in the store.
class Store {
  static bool get grenadesUnlocked => Wallet.owns('grenades');
  static const int grenadesPerLife = 3;
  static const int grenadesPrice = 450;
}
