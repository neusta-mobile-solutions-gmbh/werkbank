import 'package:werkbank/src/global_state/global_state.dart';
import 'package:werkbank/src/persistence/persistence.dart';

// TODO: document
class GlobalStateControllerBuildData {
  GlobalStateControllerBuildData({
    required this.jsonStore,
    required this.globalState,
  });

  final JsonStore jsonStore;
  final GlobalState globalState;
}
