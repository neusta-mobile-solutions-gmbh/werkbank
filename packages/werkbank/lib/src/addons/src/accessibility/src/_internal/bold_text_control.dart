import 'package:material_ui/material_ui.dart';
import 'package:werkbank/src/_internal/src/localizations/localizations.dart';
import 'package:werkbank/src/addon_api/addon_api.dart';
import 'package:werkbank/src/addons/src/accessibility/accessibility.dart';
import 'package:werkbank/src/components/components.dart';

class BoldTextControl extends StatelessWidget {
  const BoldTextControl({super.key});

  @override
  Widget build(BuildContext context) {
    final accessibility = SettingsControlSection.access
        .globalStateOf(context)
        .accessibility;
    return WControlItem(
      title: Text(context.sL10n.addons.accessibility.controls.boldText),
      control: WSwitch(
        value: accessibility.watchBoldText(context),
        onChanged: (value) {
          accessibility.boldText.value = value;
        },
        falseLabel: Text(context.sL10n.generic.yesNoSwitch.no),
        trueLabel: Text(context.sL10n.generic.yesNoSwitch.yes),
      ),
    );
  }
}
