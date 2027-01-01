import 'package:material_ui/material_ui.dart';
import 'package:werkbank/src/_internal/src/localizations/localizations.dart';
import 'package:werkbank/src/addon_api/addon_api.dart';
import 'package:werkbank/src/addons/src/accessibility/accessibility.dart';
import 'package:werkbank/src/addons/src/accessibility/src/_internal/semantics_inspector/node_info/semantics_inspector_node_info.dart';
import 'package:werkbank/src/addons/src/accessibility/src/_internal/semantics_inspector/semantics_inspector_tree.dart';
import 'package:werkbank/src/addons/src/accessibility/src/_internal/semantics_mode_control.dart';
import 'package:werkbank/src/addons/src/accessibility/src/_internal/semantics_monitor.dart';
import 'package:werkbank/src/components/components.dart';

class SemanticsInspector extends StatelessWidget {
  const SemanticsInspector({super.key});

  static Color colorForSemanticsNodeId(int id) {
    final rainbow = Colors.primaries.sublist(0, Colors.primaries.length - 2);
    // This maximizes the color difference with close ids.
    const goldenRatioConjugate = 0.618033988749895;
    return rainbow[(id * goldenRatioConjugate * rainbow.length).floor() %
        rainbow.length];
  }

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        SemanticsModeControl(),
        _SemanticsInspectorPanel(),
      ],
    );
  }
}

class _SemanticsInspectorPanel extends StatelessWidget {
  const _SemanticsInspectorPanel();

  @override
  Widget build(BuildContext context) {
    final semanticsMode = InspectControlSection.access
        .globalStateOf(context)
        .accessibility
        .watchSemanticsMode(context);
    final isActive = switch (semanticsMode) {
      SemanticsMode.none => false,
      SemanticsMode.overlay ||
      SemanticsMode.inspection ||
      SemanticsMode.sideBySide => true,
    };
    return WAnimatedVisibility(
      visible: isActive,
      disposeInvisible: true,
      padding: const EdgeInsets.only(top: 16),
      child: _SemanticsInspectorPanelContent(
        controller: InspectControlSection.access
            .compositionOf(context)
            .accessibility
            .semanticsInspectorController
            .semanticsMonitorController,
      ),
    );
  }
}

class _SemanticsInspectorPanelContent extends StatefulWidget {
  const _SemanticsInspectorPanelContent({required this.controller});

  final SemanticsMonitorController controller;

  @override
  State<_SemanticsInspectorPanelContent> createState() =>
      _SemanticsInspectorPanelContentState();
}

class _SemanticsInspectorPanelContentState
    extends State<_SemanticsInspectorPanelContent> {
  late SemanticsMonitoringSubscription subscription;

  @override
  void initState() {
    super.initState();
    subscription = widget.controller.subscribe();
  }

  @override
  void didUpdateWidget(_SemanticsInspectorPanelContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      subscription.cancel();
      subscription = widget.controller.subscribe();
    }
  }

  @override
  void dispose() {
    subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sl10n = context.sL10n;
    final accessibility = InspectControlSection.access
        .globalStateOf(context)
        .accessibility;
    final semanticsMode = accessibility.watchSemanticsMode(context);
    final isSideBySide = switch (semanticsMode) {
      SemanticsMode.none ||
      SemanticsMode.overlay ||
      SemanticsMode.inspection => false,
      SemanticsMode.sideBySide => true,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WAnimatedVisibility(
              visible: isSideBySide,
              padding: const EdgeInsets.only(bottom: 16),
              child: WControlItem(
                title: Text(sl10n.addons.accessibility.controls.splitAxis.name),
                control: WSwitch(
                  value: switch (accessibility.watchSplitAxis(context)) {
                    Axis.horizontal => true,
                    Axis.vertical => false,
                  },
                  onChanged: (value) => accessibility.splitAxis.value = value
                      ? Axis.horizontal
                      : Axis.vertical,
                  falseLabel: Text(
                    sl10n
                        .addons
                        .accessibility
                        .controls
                        .splitAxis
                        .values
                        .vertical,
                  ),
                  trueLabel: Text(
                    sl10n
                        .addons
                        .accessibility
                        .controls
                        .splitAxis
                        .values
                        .horizontal,
                  ),
                ),
              ),
            ),
            SemanticsInspectorTree(
              subscription: subscription,
            ),
          ],
        ),
        SemanticsInspectorNodeInfo(subscription: subscription),
        WControlItem(
          title: Text(
            sl10n.addons.accessibility.controls.semanticsInspectionScope.name,
          ),
          control: WDropdown<SemanticsInspectionScope>(
            value: accessibility.watchSemanticsInspectionScope(context),
            onChanged: (value) {
              accessibility.semanticsInspectionScope.value = value;
            },
            items: [
              WDropdownMenuItem(
                value: SemanticsInspectionScope.useCase,
                child: Text(
                  sl10n
                      .addons
                      .accessibility
                      .controls
                      .semanticsInspectionScope
                      .values
                      .useCase,
                ),
              ),
              WDropdownMenuItem(
                value: SemanticsInspectionScope.app,
                child: Text(
                  sl10n
                      .addons
                      .accessibility
                      .controls
                      .semanticsInspectionScope
                      .values
                      .app,
                ),
              ),
            ],
          ),
        ),
        WControlItem(
          title: Text(sl10n.addons.accessibility.controls.mergedSemanticsNodes),
          control: WSwitch(
            value: accessibility.watchShowMergedSemanticsNodes(context),
            onChanged: (value) =>
                accessibility.showMergedSemanticsNodes.value = value,
            falseLabel: Text(sl10n.generic.showHideSwitch.hide),
            trueLabel: Text(sl10n.generic.showHideSwitch.show),
          ),
        ),
        WControlItem(
          title: Text(sl10n.addons.accessibility.controls.hiddenSemanticsNodes),
          control: WSwitch(
            value: accessibility.watchShowHiddenSemanticsNodes(context),
            onChanged: (value) =>
                accessibility.showHiddenSemanticsNodes.value = value,
            falseLabel: Text(sl10n.generic.showHideSwitch.hide),
            trueLabel: Text(sl10n.generic.showHideSwitch.show),
          ),
        ),
      ],
    );
  }
}
