import 'package:material_ui/material_ui.dart';
import 'package:werkbank/src/addons/src/accessibility/src/_internal/colorblindness_overlay/colorblindness_type.dart';
import 'package:werkbank/src/global_state/global_state.dart';

class AccessibilityController extends GlobalStateController
    with PersistedGlobalStateControllerMixin {
  final textScaleFactor = ValueNotifier<double>(1);
  final boldText = ValueNotifier<bool>(false);
  final semanticsMode = ValueNotifier<SemanticsMode>(SemanticsMode.none);
  final splitAxis = ValueNotifier<Axis>(Axis.vertical);
  final semanticsInspectionScope = ValueNotifier<SemanticsInspectionScope>(
    SemanticsInspectionScope.useCase,
  );
  final showMergedSemanticsNodes = ValueNotifier<bool>(false);
  final showHiddenSemanticsNodes = ValueNotifier<bool>(true);
  final simulatedColorBlindnessType = ValueNotifier<ColorBlindnessType?>(
    null,
  );

  late final Listenable _listenable = Listenable.merge([
    textScaleFactor,
    boldText,
    semanticsMode,
    splitAxis,
    semanticsInspectionScope,
    showMergedSemanticsNodes,
    showHiddenSemanticsNodes,
    simulatedColorBlindnessType,
  ]);

  static const _textScaleFactorKey = 'textScaleFactor';
  static const _boldTextKey = 'boldText';
  static const _semanticsModeKey = 'semanticsMode';
  static const _splitAxisKey = 'splitAxis';
  static const _semanticsInspectionScopeKey = 'semanticsInspectionScope';
  static const _showMergedSemanticsNodesKey = 'showMergedSemanticsNodes';
  static const _showHiddenSemanticsNodesKey = 'showHiddenSemanticsNodes';
  static const _simulatedColorBlindnessTypeKey = 'simulatedColorBlindnessType';

  double watchTextScaleFactor(BuildContext context) =>
      _InheritedAccessibility.of(
        context,
        _AccessibilityAspect.textScaleFactor,
      ).textScaleFactor;

  bool watchBoldText(BuildContext context) => _InheritedAccessibility.of(
    context,
    _AccessibilityAspect.boldText,
  ).boldText;

  SemanticsMode watchSemanticsMode(BuildContext context) =>
      _InheritedAccessibility.of(
        context,
        _AccessibilityAspect.semanticsMode,
      ).semanticsMode;

  Axis watchSplitAxis(BuildContext context) => _InheritedAccessibility.of(
    context,
    _AccessibilityAspect.splitAxis,
  ).splitAxis;

  SemanticsInspectionScope watchSemanticsInspectionScope(
    BuildContext context,
  ) => _InheritedAccessibility.of(
    context,
    _AccessibilityAspect.semanticsInspectionScope,
  ).semanticsInspectionScope;

  bool watchShowMergedSemanticsNodes(BuildContext context) =>
      _InheritedAccessibility.of(
        context,
        _AccessibilityAspect.showMergedSemanticsNodes,
      ).showMergedSemanticsNodes;

  bool watchShowHiddenSemanticsNodes(BuildContext context) =>
      _InheritedAccessibility.of(
        context,
        _AccessibilityAspect.showHiddenSemanticsNodes,
      ).showHiddenSemanticsNodes;

  ColorBlindnessType? watchSimulatedColorBlindnessType(
    BuildContext context,
  ) => _InheritedAccessibility.of(
    context,
    _AccessibilityAspect.simulatedColorBlindnessType,
  ).simulatedColorBlindnessType;

  @override
  String get jsonStoreKey => 'accessibility';

  @override
  Listenable get jsonChangedListenable => _listenable;

  @override
  void tryLoadFromJson(Object? json, {required bool isWarmStart}) {
    if (json is! Map<String, Object?>) {
      return;
    }
    if (json[_textScaleFactorKey] case final num value) {
      textScaleFactor.value = value.toDouble();
    }
    if (json[_boldTextKey] case final bool value) {
      boldText.value = value;
    }
    if (json[_splitAxisKey] case final String name) {
      splitAxis.value = Axis.values.asNameMap()[name] ?? splitAxis.value;
    }
    if (json[_semanticsInspectionScopeKey] case final String name) {
      semanticsInspectionScope.value =
          SemanticsInspectionScope.values.asNameMap()[name] ??
          semanticsInspectionScope.value;
    }
    if (json[_showMergedSemanticsNodesKey] case final bool value) {
      showMergedSemanticsNodes.value = value;
    }
    if (json[_showHiddenSemanticsNodesKey] case final bool value) {
      showHiddenSemanticsNodes.value = value;
    }
    // Modes that change what is displayed are only restored on a warm start,
    // since the user likely expects them to be off after a cold start.
    if (!isWarmStart) {
      return;
    }
    if (json[_semanticsModeKey] case final String name) {
      semanticsMode.value =
          SemanticsMode.values.asNameMap()[name] ?? semanticsMode.value;
    }
    if (json[_simulatedColorBlindnessTypeKey] case final String name) {
      simulatedColorBlindnessType.value = ColorBlindnessType.values
          .asNameMap()[name];
    }
  }

  @override
  Object? toJson() {
    return {
      _textScaleFactorKey: textScaleFactor.value,
      _boldTextKey: boldText.value,
      _semanticsModeKey: semanticsMode.value.name,
      _splitAxisKey: splitAxis.value.name,
      _semanticsInspectionScopeKey: semanticsInspectionScope.value.name,
      _showMergedSemanticsNodesKey: showMergedSemanticsNodes.value,
      _showHiddenSemanticsNodesKey: showHiddenSemanticsNodes.value,
      _simulatedColorBlindnessTypeKey: simulatedColorBlindnessType.value?.name,
    };
  }

  @override
  void dispose() {
    super.dispose();
    textScaleFactor.dispose();
    boldText.dispose();
    semanticsMode.dispose();
    splitAxis.dispose();
    semanticsInspectionScope.dispose();
    showMergedSemanticsNodes.dispose();
    showHiddenSemanticsNodes.dispose();
    simulatedColorBlindnessType.dispose();
  }

  @override
  Widget build(
    BuildContext context,
    GlobalStateControllerBuildData data,
    Widget child,
  ) {
    final superChild = super.build(context, data, child);
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) => _InheritedAccessibility(
        textScaleFactor: textScaleFactor.value,
        boldText: boldText.value,
        semanticsMode: semanticsMode.value,
        splitAxis: splitAxis.value,
        semanticsInspectionScope: semanticsInspectionScope.value,
        showMergedSemanticsNodes: showMergedSemanticsNodes.value,
        showHiddenSemanticsNodes: showHiddenSemanticsNodes.value,
        simulatedColorBlindnessType: simulatedColorBlindnessType.value,
        child: superChild,
      ),
    );
  }
}

extension AccessibilityGlobalStateExtension on GlobalState {
  AccessibilityController get accessibility => get<AccessibilityController>();

  AccessibilityController? get maybeAccessibility =>
      maybeGet<AccessibilityController>();
}

enum SemanticsMode {
  none,
  overlay,
  inspection,
  sideBySide,
}

enum SemanticsInspectionScope {
  useCase,
  app,
}

enum _AccessibilityAspect {
  textScaleFactor,
  boldText,
  semanticsMode,
  splitAxis,
  semanticsInspectionScope,
  showMergedSemanticsNodes,
  showHiddenSemanticsNodes,
  simulatedColorBlindnessType,
}

class _InheritedAccessibility extends InheritedModel<_AccessibilityAspect> {
  const _InheritedAccessibility({
    required this.textScaleFactor,
    required this.boldText,
    required this.semanticsMode,
    required this.splitAxis,
    required this.semanticsInspectionScope,
    required this.showMergedSemanticsNodes,
    required this.showHiddenSemanticsNodes,
    required this.simulatedColorBlindnessType,
    required super.child,
  });

  static _InheritedAccessibility of(
    BuildContext context,
    _AccessibilityAspect aspect,
  ) {
    final model = InheritedModel.inheritFrom<_InheritedAccessibility>(
      context,
      aspect: aspect,
    );
    assert(
      model != null,
      'No AccessibilityController was found in the widget tree. '
      'Make sure that the AccessibilityAddon is active.',
    );
    return model!;
  }

  final double textScaleFactor;
  final bool boldText;
  final SemanticsMode semanticsMode;
  final Axis splitAxis;
  final SemanticsInspectionScope semanticsInspectionScope;
  final bool showMergedSemanticsNodes;
  final bool showHiddenSemanticsNodes;
  final ColorBlindnessType? simulatedColorBlindnessType;

  bool _hasChanged(
    _InheritedAccessibility oldWidget,
    _AccessibilityAspect aspect,
  ) {
    return switch (aspect) {
      _AccessibilityAspect.textScaleFactor =>
        textScaleFactor != oldWidget.textScaleFactor,
      _AccessibilityAspect.boldText => boldText != oldWidget.boldText,
      _AccessibilityAspect.semanticsMode =>
        semanticsMode != oldWidget.semanticsMode,
      _AccessibilityAspect.splitAxis => splitAxis != oldWidget.splitAxis,
      _AccessibilityAspect.semanticsInspectionScope =>
        semanticsInspectionScope != oldWidget.semanticsInspectionScope,
      _AccessibilityAspect.showMergedSemanticsNodes =>
        showMergedSemanticsNodes != oldWidget.showMergedSemanticsNodes,
      _AccessibilityAspect.showHiddenSemanticsNodes =>
        showHiddenSemanticsNodes != oldWidget.showHiddenSemanticsNodes,
      _AccessibilityAspect.simulatedColorBlindnessType =>
        simulatedColorBlindnessType != oldWidget.simulatedColorBlindnessType,
    };
  }

  @override
  bool updateShouldNotify(_InheritedAccessibility oldWidget) {
    return _AccessibilityAspect.values.any(
      (aspect) => _hasChanged(oldWidget, aspect),
    );
  }

  @override
  bool updateShouldNotifyDependent(
    _InheritedAccessibility oldWidget,
    Set<_AccessibilityAspect> dependencies,
  ) {
    return dependencies.any((aspect) => _hasChanged(oldWidget, aspect));
  }
}
