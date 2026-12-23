/// @docImport 'package:werkbank/src/persistence/persistence.dart';
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
import 'package:werkbank/src/global_state/global_state.dart';
import 'package:werkbank/src/persistence/persistence.dart';
import 'package:werkbank/src/utils/utils.dart';

/// When using this mixin, you must implement the [tryLoadFromJson]
/// and [toJson] methods to load and persist the state.
/// Once the [GlobalStateController] changes its state in a way that
/// would change the value returned by [toJson], the [jsonChangedListenable]
/// must notify its listeners.
/// By default, this is the [GlobalStateController] itself, so calling
/// [ChangeNotifier.notifyListeners] is enough.
mixin PersistedGlobalStateControllerMixin on GlobalStateController {
  @visibleForOverriding
  /// Used as a key to store the json produced by
  /// the [toJson] method in the [JsonStore] defined by
  /// the used [PersistenceConfig].
  String get jsonStoreKey;

  // TODO: Do we really have to always return the same instance?
  @visibleForOverriding
  /// A listenable that notifies its listeners if the value returned by
  /// [toJson] has changed.
  ///
  /// Defaults to the [GlobalStateController] itself.
  /// Override this if the state should be persisted at different times.
  /// For example if only a subset of this controllers state is persisted,
  /// you can override this to reduce unnecessary writes.
  /// Also consider using [NotifiablePersistedGlobalStateControllerMixin]
  /// for convenience.
  ///
  /// The getter must always return the same [Listenable] instance over
  /// the lifetime of the [GlobalStateController].
  Listenable get jsonChangedListenable => this;

  @visibleForOverriding
  void tryLoadFromJson(Object? json, {required bool isWarmStart});

  @visibleForOverriding
  Object? toJson();

  late final ListenableSubscription _jsonChangedSubscription;

  @override
  void init<C extends GlobalStateController>(GlobalStateControllerData data) {
    super.init<C>(data);
    try {
      tryLoadFromJson(
        data.jsonStore.get(jsonStoreKey),
        isWarmStart: data.isWarmStart,
      );
    } on Object catch (e, stackTrace) {
      Zone.current.handleUncaughtError(e, stackTrace);
    }
    _jsonChangedSubscription = jsonChangedListenable.listen(
      () {
        try {
          final json = toJson();
          data.jsonStore.set(jsonStoreKey, json);
        } on Object catch (e, stackTrace) {
          Zone.current.handleUncaughtError(e, stackTrace);
        }
      },
    );
  }

  @override
  void dispose() {
    _jsonChangedSubscription.cancel();
    super.dispose();
  }
}
