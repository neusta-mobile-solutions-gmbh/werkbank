import 'package:material_ui/material_ui.dart';
import 'package:werkbank/src/addon_api/addon_api.dart';
import 'package:werkbank/src/addons/src/localization/localization.dart';

class LocalizationsApplier extends StatelessWidget {
  const LocalizationsApplier({
    super.key,
    required this.localizationsDelegates,
    required this.child,
  });

  final List<LocalizationsDelegate<dynamic>> localizationsDelegates;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final localeController = AffiliationTransitionLayerEntry.access
        .globalStateOf(context)
        .locale;
    return ListenableBuilder(
      // TODO: Use watch?
      listenable: localeController,
      builder: (context, child) => Localizations.override(
        context: context,
        locale: localeController.selectedLocale,
        delegates: localizationsDelegates,
        child: child,
      ),
      child: child,
    );
  }
}
