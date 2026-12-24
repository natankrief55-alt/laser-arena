/// What a drill is told to do in one mission of the campaign. Without orders
/// it goes on in endless waves that get harder.
class Orders {
  final int level; // as hard as this wave of the endless drill
  final List<int> waves; // how many enemies come in each
  final int together; // at most this many at once
  final double far; // how much further back than usual
  final double hurt; // how much their hits cost, 1 is usual
  final bool boss; // leads the last wave
  const Orders({required this.level, required this.waves, required this.together, this.far = 1, this.hurt = 1, this.boss = false});

  int get enemies => waves.fold(0, (a, n) => a + n) + (boss ? 1 : 0);
}
