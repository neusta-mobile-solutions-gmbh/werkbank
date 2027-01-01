import 'package:material_ui/material_ui.dart';
import 'package:werkbank/src/_internal/src/localizations/localizations.dart';
import 'package:werkbank/src/addon_api/addon_api.dart';
import 'package:werkbank/src/addons/src/localization/localization.dart';
import 'package:werkbank/src/components/components.dart';

class LocaleSelector extends StatelessWidget {
  const LocaleSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final localeController = SettingsControlSection.access
        .globalStateOf(context)
        .locale;
    return WControlItem(
      title: Text(context.sL10n.addons.localization.controls.locale),
      control: ListenableBuilder(
        listenable: localeController,
        builder: (context, _) {
          return WDropdown<Locale>(
            value: localeController.selectedLocale,
            onChanged: (value) {
              localeController.selectedLocale = value;
            },
            items: [
              for (final locale in localeController.availableLocales)
                WDropdownMenuItem(
                  value: locale,
                  child: Text(
                    locale.toLanguageTag(),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
