/// @docImport 'package:werkbank/src/global_state/global_state.dart';
library;

import 'package:werkbank/src/persistence/persistence.dart';

// TODO: document
class GlobalStateControllerInitData {
  GlobalStateControllerInitData({
    required this.jsonStore,
    required this.isWarmStart,
  });

  /// A [JsonStore] used to persist data stored in the [GlobalStateController].
  ///
  /// Consider using [PersistedGlobalStateControllerMixin],
  /// which already handles most of the boilerplate for persisting state.
  /// Using [jsonStore] directly is rarely needed.
  final JsonStore jsonStore;

  // TODO: Add rawJsonStore without prefix to implement backwards compatibility?

  // TODO: Doc
  final bool isWarmStart;
}
