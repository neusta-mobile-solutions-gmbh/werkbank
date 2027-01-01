import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:werkbank/src/global_state/global_state.dart';

class LocaleController extends ChangeNotifierGlobalStateController
    with
        PersistedGlobalStateControllerMixin,
        SelfListeningPersistedGlobalStateControllerMixin {
  List<Locale> _availableLocales = const [];

  List<Locale> get availableLocales => _availableLocales;

  Locale? _selectedLocale;

  /// The language tag loaded from the persisted state, which is resolved to
  /// a [Locale] once the [availableLocales] are known.
  String? _loadedLanguageTag;

  Locale get selectedLocale => _selectedLocale!;

  /// Sets the [selectedLocale].
  ///
  /// The [locale] must be one of the [availableLocales].
  set selectedLocale(Locale locale) {
    if (!_availableLocales.contains(locale)) {
      throw ArgumentError.value(
        locale,
        'locale',
        'Must be one of the available locales $_availableLocales',
      );
    }
    if (_selectedLocale == locale) {
      return;
    }
    _selectedLocale = locale;
    notifyListeners();
  }

  void updateLocales(List<Locale> locales) {
    // TODO: Should we really do this? Should we even keep the available locales as state?
    final haveLocalesChanged = !const ListEquality<Locale>().equals(
      _availableLocales,
      locales,
    );
    _availableLocales = UnmodifiableListView(locales);
    final loadedLanguageTag = _loadedLanguageTag;
    _loadedLanguageTag = null;
    final previousLocale =
        _selectedLocale ??
        locales.firstWhereOrNull(
          (locale) => locale.toLanguageTag() == loadedLanguageTag,
        );
    final newLocale = previousLocale != null && locales.contains(previousLocale)
        ? previousLocale
        : locales.first;
    final hasSelectedLocaleChanged = _selectedLocale != newLocale;
    _selectedLocale = newLocale;
    if (haveLocalesChanged || hasSelectedLocaleChanged) {
      notifyListeners();
    }
  }

  @override
  String get jsonStoreKey => 'locale';

  @override
  void tryLoadFromJson(Object? json, {required bool isWarmStart}) {
    if (json is String) {
      _loadedLanguageTag = json;
    }
  }

  @override
  Object? toJson() {
    return _selectedLocale?.toLanguageTag();
  }
}

extension LocaleGlobalStateExtension on GlobalState {
  LocaleController get locale => get<LocaleController>();

  LocaleController? get maybeLocale => maybeGet<LocaleController>();
}
