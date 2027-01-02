class Pretended {
  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => 0;
}

class Follower extends Pretended {}
