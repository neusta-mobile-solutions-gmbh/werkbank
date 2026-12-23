import 'package:werkbank/src/persistence/persistence.dart';

// TODO: document
class GlobalStateControllerInitData {
  GlobalStateControllerInitData({
    required this.jsonStore,
    required this.isWarmStart,
  });

  final JsonStore jsonStore;
  final bool isWarmStart;
}
