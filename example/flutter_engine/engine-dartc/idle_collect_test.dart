// Closes the room for new objects at awkward moments and checks that all that
// is held still reads as it was written.
import 'dart:typed_data';

import 'package:dartc_libraries/primitives.dart'
    show closeYoungRoom, collections, youngRoom;

class Node {
  Node(this.id, this.name, this.data, this.next);
  final int id;
  final String name;
  final List<int> data;
  Node? next;
}

var _seed = 12345;
int random(int below) {
  _seed = (_seed * 1103515245 + 12345) & 0x7fffffff;
  return (_seed >> 8) % below;
}

Node make(int id) {
  final n = random(40) + 1;
  final data = random(50) == 0
      ? Uint8List.fromList(List.generate(20000, (i) => (id + i) & 255))
      : List<int>.generate(n, (i) => id + i);
  return Node(id, 'node $id', data, null);
}

bool sound(Node node) {
  if (node.name != 'node ${node.id}') return false;
  final data = node.data;
  final bytes = data is Uint8List;
  for (var i = 0; i < data.length; i += bytes ? 997 : 1) {
    if (data[i] != (bytes ? (node.id + i) & 255 : node.id + i)) return false;
  }
  return true;
}

void main(List<String> arguments) {
  final rounds = int.parse(arguments[0]), size = int.parse(arguments[1]);
  final held = List<Node>.generate(size, make);
  final byName = <String, Node>{};
  var next = size, closed = 0, brought = 0;
  var roomSeen = youngRoom();
  Object? newest;
  for (var round = 0; round < rounds; round++) {
    for (var i = random(200); i >= 0; i--) {
      final at = random(size), node = make(next++);
      // Old objects get references to new ones, and new ones to old ones.
      node.next = held[random(size)];
      node.next!.next = null;
      held[at] = node;
      if (random(20) == 0) byName[node.name] = node;
    }
    if (byName.length > 500) byName.clear();
    if (random(3) == 0) {
      closeYoungRoom();
      closed++;
      final before = collections();
      switch (random(4)) {
        case 0:
          for (var i = 0; i < 1000 && collections() == before; i++) {
            newest = Object();
          }
        case 1:
          newest = make(next++);
        case 2:
          newest = List<Object?>.filled(1 + random(3000), null);
        case 3:
          // Closed twice, with nothing new between.
          closeYoungRoom();
          newest = 'text $round ${next}';
      }
      if (collections() != before) brought++;
      roomSeen = youngRoom();
    }
    if (round % 7 == 0) {
      for (var i = 0; i < size; i += 13) {
        final node = held[i];
        if (!sound(node) || (node.next != null && !sound(node.next!))) {
          throw StateError('broken in round $round at $i');
        }
      }
      for (final MapEntry(:key, :value) in byName.entries) {
        if (key != value.name || !sound(value)) {
          throw StateError('broken map in round $round');
        }
      }
    }
  }
  if (!held.every(sound)) throw StateError('broken at the end');
  print('sound: rounds=$rounds closed=$closed broughtAtOnce=$brought '
      'collections=${collections()} made=$next room=$roomSeen '
      '${newest == null ? "" : "ok"}');
}
