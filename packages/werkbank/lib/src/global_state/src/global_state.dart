/// @docImport 'package:werkbank/src/widgets/widgets.dart';
library;

import 'package:werkbank/src/global_state/global_state.dart';

/* TODO: Should we still encourage extension methods with get AND maybeGet?
     Maybe just one of them? Probably get for convenience. */
/// An object that provides access to all [GlobalStateController]s that
/// have been registered, either by addons or by the [WerkbankApp] itself.
///
/// The [get] and [maybeGet] methods can be used to retrieve
/// a registered [GlobalStateController] by its type.
///
/// Addon authors should consider creating an extension on this class
/// that add convenience getters for their own [GlobalStateController]s.
/// That way users can easily customize the addons initial state by
/// providing a [GlobalStateConfig.initialize] callback that uses
/// those convenience getters to access and modify the controllers.
abstract class GlobalState {
  /// {@template werkbank.global_state_locator.get}
  /// Returns the [GlobalStateController] with the given type [C] that was
  /// registered in the [GlobalStateControllerRegistry].
  /// {@endtemplate}
  C get<C extends GlobalStateController>() {
    final controller = maybeGet<C>();
    if (controller == null) {
      throw StateError(
        'No GlobalStateController of type $C was registered in the '
        'GlobalStateControllerRegistry.',
      );
    }
    return controller;
  }

  /// {@macro werkbank.global_state_locator.get}
  ///
  /// If no controller of type [C] was registered, returns `null`.
  C? maybeGet<C extends GlobalStateController>();
}
