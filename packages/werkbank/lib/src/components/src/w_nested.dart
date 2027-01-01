import 'package:flutter/widgets.dart';
import 'package:werkbank/src/utils/utils.dart';

/// {@category Werkbank Components}
class WNested extends StatelessWidget {
  const WNested({
    super.key,
    required this.entries,
    required this.child,
  });

  final List<WNestedEntry> entries;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    assert(
      entries.map((e) => e.key).toSet().length == entries.length,
      'The keys of the entries of a WNested must be unique.',
    );
    // The element is used as part of the keys, so that they are unique
    // across multiple WNested instances and stable across rebuilds.
    Widget result = KeyedSubtree(
      key: _GlobalValueKey(context),
      child: child,
    );
    for (final entry in entries.reversed) {
      // We need to store this, because result will have changed by the time
      // the builder is called.
      final child = result;
      result = Builder(
        key: _GlobalValueKey((context, entry.key)),
        builder: (context) {
          return entry.builder(context, child);
        },
      );
    }
    return result;
  }
}

@immutable
class WNestedEntry {
  const WNestedEntry({
    required this.key,
    required this.builder,
  });

  final LocalKey key;
  final WrapperBuilder builder;
}

class _GlobalValueKey extends GlobalKey {
  const _GlobalValueKey(this.value) : super.constructor();

  final Object? value;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is _GlobalValueKey && other.value == value;
  }

  @override
  int get hashCode => value.hashCode;
}
