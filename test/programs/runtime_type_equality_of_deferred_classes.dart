// A class with a getter of its own in a deferred library can pretend to be a
// class of the program that compares before the library is loaded.
import 'support/deferred_pretender.dart' deferred as later;
import 'support/pretended.dart';

@pragma('vm:never-inline')
bool same(Pretended a, Object b) => a.runtimeType == b.runtimeType;

void main() async {
  final objects = <Object>[Pretended(), Follower(), 1, 'text'];
  void compare() {
    for (final b in objects) {
      print('${same(Pretended(), b)} ${Pretended() == b}');
    }
  }

  compare();
  await later.loadLibrary();
  objects.add(later.pretender());
  compare();
}
