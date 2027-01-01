import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:werkbank/src/global_state/global_state.dart';

// TODO: Use wherever possible.
// TODO: document
abstract class ValueGlobalStateController<T>
    extends ChangeNotifierGlobalStateController
    implements ValueListenable<T> {
  ValueGlobalStateController(this._value);

  T _value;

  @override
  T get value => _value;

  set value(T newValue) {
    if (_value == newValue) {
      return;
    }
    _value = newValue;
    notifyListeners();
  }

  T watch(BuildContext context) => _watch(context);

  late final T Function(BuildContext context) _watch;
  late final Widget Function({required T value, required Widget child})
  _inherited;

  @override
  void init<C extends GlobalStateController>(
    GlobalStateControllerInitData data,
  ) {
    super.init<C>(data);
    _watch = _InheritedValue.of<C, T>;
    _inherited = ({required value, required child}) => _InheritedValue<C, T>(
      value: value,
      child: child,
    );
  }

  @override
  Widget build(
    BuildContext context,
    GlobalStateControllerBuildData data,
    Widget child,
  ) {
    final superChild = super.build(context, data, child);
    return ValueListenableBuilder(
      valueListenable: this,
      builder: (context, value, _) {
        return _inherited(
          value: value,
          child: superChild,
        );
      },
    );
  }
}

class _InheritedValue<C, T> extends InheritedWidget {
  const _InheritedValue({
    required this.value,
    required super.child,
  });

  static T of<C, T>(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<_InheritedValue<C, T>>();
    return widget!.value;
  }

  final T value;

  @override
  bool updateShouldNotify(_InheritedValue<C, T> old) {
    return value != old.value;
  }
}
