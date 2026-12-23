/// Extras that are planned as paid add-ons. Everything is unlocked while the
/// game is in beta; flip these off and gate them behind purchases later.
class Store {
  static const bool beta = true;
  static bool get grenadesUnlocked => beta;
  static const int grenadesPerLife = 3;
}
