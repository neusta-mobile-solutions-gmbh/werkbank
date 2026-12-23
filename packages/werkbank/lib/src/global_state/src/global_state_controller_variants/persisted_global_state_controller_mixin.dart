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
///
/// Changes are not saved immediately, but debounced, so that frequent changes
/// do not cause frequent writes.
/// Pending changes are saved when the app leaves the foreground and when
/// the [GlobalStateController] is disposed.
/// Therefore [toJson] may be called during [dispose].
mixin PersistedGlobalStateControllerMixin on GlobalStateController {
  @visibleForOverriding
  /// Used as a key to store the json produced by
  /// the [toJson] method in the [JsonStore] defined by
  /// the used [PersistenceConfig].
  String get jsonStoreKey;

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
  /// This getter is only read once, when the [GlobalStateController] is
  /// initialized. Returning a different [Listenable] later has no effect.
  Listenable get jsonChangedListenable => this;

  @visibleForOverriding
  void tryLoadFromJson(Object? json, {required bool isWarmStart});

  @visibleForOverriding
  Object? toJson();

  static const _saveDebounceDuration = Duration(milliseconds: 500);

  late final JsonStore _jsonStore;
  late final ListenableSubscription _jsonChangedSubscription;
  late final AppLifecycleListener _appLifecycleListener;
  Timer? _saveTimer;

  @override
  void init<C extends GlobalStateController>(
    GlobalStateControllerInitData data,
  ) {
    super.init<C>(data);
    _jsonStore = data.jsonStore;
    try {
      tryLoadFromJson(
        _jsonStore.get(jsonStoreKey),
        isWarmStart: data.isWarmStart,
      );
    } on Object catch (e, stackTrace) {
      Zone.current.handleUncaughtError(e, stackTrace);
    }
    _jsonChangedSubscription = jsonChangedListenable.listen(_scheduleSave);
    // The app may be terminated without further notice once it is no longer
    // in the foreground, so pending changes are saved right away.
    // There is no such notification before a hot restart, so changes
    // within the debounce duration before a hot restart are lost.
    _appLifecycleListener = AppLifecycleListener(
      onInactive: _savePendingChanges,
    );
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDebounceDuration, _save);
  }

  void _savePendingChanges() {
    final saveTimer = _saveTimer;
    if (saveTimer == null) {
      return;
    }
    saveTimer.cancel();
    _save();
  }

  void _save() {
    _saveTimer = null;
    try {
      _jsonStore.set(jsonStoreKey, toJson());
    } on Object catch (e, stackTrace) {
      Zone.current.handleUncaughtError(e, stackTrace);
    }
  }

  @override
  void dispose() {
    _jsonChangedSubscription.cancel();
    _appLifecycleListener.dispose();
    _savePendingChanges();
    super.dispose();
  }
}
