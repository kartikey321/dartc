import 'pretended.dart';

class Pretender {
  @override
  Type get runtimeType => Pretended;
}

Object pretender() => Pretender();
