# Persistence overhaul (branch `persistence-overhaul-global-state-controller-mixins`)

Paths are relative to `packages/werkbank/lib/src` unless stated otherwise.

## Contents
- [Summary](#summary)
- [Vision and motivation](#vision-and-motivation)
- [Architecture](#architecture)
- [Design decisions](#design-decisions)
- [Design revisions under consideration](#design-revisions-under-consideration)
- [Migrated state](#migrated-state)
- [Other changes in the branch](#other-changes-in-the-branch)
- [Breaking changes so far](#breaking-changes-so-far)
- [Todo](#todo)

## Summary

On `main`, "persistence" meant `WerkbankPersistence`: a widget that created `SharedPreferencesWithCache` and a fixed map of `PersistentController`s (ChangeNotifiers that wrote JSON strings under an `id`). Addons could add controllers through the experimental `Addon.controllerMapFactory`, and widgets reached them through accessor methods (`historyOf`, `acknowledgedController`, `persistentControllerOf<T>`). Much other app-wide state (background, theming, Werkbank theme, panel sizes, selected tab) lived in ad-hoc `*Manager` StatefulWidgets in the management layer, or was not persisted at all.

This branch replaces that with two separate concepts:

1. **Global state**: `GlobalStateController`s, registered by type through a `GlobalStateControllerRegistry` by Werkbank itself and by addons (`Addon.registerGlobalStateControllers`). They live for the lifetime of the app and are reached through a `GlobalState` object (`AddonAccessor.globalStateOf(context)`, plus typed extensions like `.werkbankApp.history`, `.background`, `.theme`).
2. **Persistence**: a small `JsonStore` abstraction (`SharedPreferencesStore`, `MemoryStore`), selected by a `PersistenceConfig`. A controller opts into persistence by mixing in `PersistedGlobalStateControllerMixin`.

Both `WerkbankApp` and `DisplayApp` now get the same machinery, with different defaults: shared prefs for the app, memory for display/tests. A `GlobalStateConfig.initialize` callback lets users put controllers into a known state at startup, for example in tests.

## Vision and motivation

As far as I can tell from the code, commits and TODOs, the goals are:

- **One concept for app-wide state.** Instead of a `*Manager` widget + `_Inherited*` + static `of`/`setXOf` per addon, plus a separate persistence controller, an addon writes one controller class. The widget plumbing (inherited widgets, persistence wiring, lifecycle) moves into the framework.
- **Persistence as an opt-in capability of a controller**, not a separate controller type. State that should not be persisted (focus nodes, transient flags) uses the same system.
- **Usable in `DisplayApp`/tests.** On `main`, persistence existed only in `WerkbankApp`, and the `WerkbankApp` accessor test was commented out ("Re-enable when persistence is fixed"). Now `DisplayApp` has global state backed by a `MemoryStore`, so tests stay isolated, and `GlobalStateConfig.initialize` can set initial state (theme, locale, background, last visited use case, …). The re-enabled `WerkbankApp` test in `test/accessor_test.dart` uses exactly this.
- **Third-party addons can do what built-in addons do.** Registration goes through the public `Addon` API, controllers are looked up by type, and addon authors are encouraged to provide `GlobalState` extensions for their controllers.
- **Robustness.** Bad stored data or a throwing controller must not break the app: loading is `tryLoadFromJson` (ignore what you can't parse), and errors in register/init/load/save are reported through `Zone.current.handleUncaughtError` instead of crashing or only being `debugPrint`ed.
- **Less magic in components.** `WResizablePanels` and `WTabView` are now controlled from outside (`WPanelController`, `index`/`onIndexChanged`), so their state can live in global state and be persisted.

## Architecture

### Subpacks
- `persistence/` (public): `JsonStore` (`get`/`set` of JSON-compatible `Object?`; `set(null)` removes), `MemoryStore`, `SharedPreferencesStore` (JSON-encodes into string prefs; writes are fire-and-forget), `PersistenceConfig` (`.new` = shared prefs, `.memory()`). It depends only on `shared_preferences`.
- `global_state/` (public, depends on `persistence`):
  - `GlobalStateController`: plain abstract base (not a `Listenable`) with protected `init<C>(GlobalStateControllerInitData)`, `dispose()`, `build(context, GlobalStateControllerBuildData, child)`. How a controller is observed is up to the subclass.
  - `GlobalStateControllerInitData`: `jsonStore` (already prefixed for the registering addon), `isWarmStart`. There is deliberately no `GlobalState` in it.
  - `GlobalStateControllerBuildData`: `jsonStore`, `globalState`.
  - `GlobalStateControllerRegistry`: `register<T>(create, {onUpdate})`, `registerWithTickerProvider<T>(create(tickerProvider), {onUpdate})`.
  - `GlobalState`: `get<T>()` / `maybeGet<T>()`.
  - `GlobalStateConfig`: `initialize(GlobalState)`, `alwaysTreatLikeWarmStart`.
  - Variants:
    - `ChangeNotifierGlobalStateController`: `extends GlobalStateController with ChangeNotifier`. The common case: the controller is observed as a whole and calls `notifyListeners()` to update the UI. Controllers whose UI listens to notifiers held by the controller (`PanelController`, `SearchQueryController`) extend `GlobalStateController` directly instead, so they don't expose a `Listenable` that never notifies.
    - `PersistedGlobalStateControllerMixin`: `jsonStoreKey`, `jsonChangedListenable`, `tryLoadFromJson(json, isWarmStart:)`, `toJson()`. It loads in `init`. Each notification of `jsonChangedListenable` (re)starts a 500 ms debounce timer, and the save runs when it fires. Pending saves are flushed when the app becomes inactive (`AppLifecycleListener.onInactive`) and in `dispose`, so `toJson` can be called during `dispose`. A hot restart gives no notice, so changes from the last 500 ms before one are lost. `jsonChangedListenable` is abstract. Controllers that aren't `Listenable`s override it with their inner notifiers (`PanelController`, `SearchQueryController`, `AccessibilityController`).
    - `SelfListeningPersistedGlobalStateControllerMixin`: `on PersistedGlobalStateControllerMixin, Listenable`, sets `jsonChangedListenable => this`, so `notifyListeners()` saves. Used by every `ChangeNotifierGlobalStateController` that is persisted.
    - `NotifiablePersistedGlobalStateControllerMixin`: an explicit `notifyJsonChanged()`. Currently unused.
    - `ValueGlobalStateController<T>`: `extends ChangeNotifierGlobalStateController implements ValueListenable<T>`, with a `value` getter and a setter that notifies only on change. In `build`, it publishes its value through an `InheritedWidget` typed by the registered type, and widgets read it with `watch(context)`. The InheritedWidget is `_InheritedValue<C, T>`, where `C` is the registered type passed to `init<C>`, so no casts are needed. It can be combined with `PersistedGlobalStateControllerMixin`. Currently unused.
- `werkbank_app_global_state/` (public): Werkbank's own controllers (`HistoryController`, `SearchQueryController`, `SectionsController`, `PanelTabController` + `PanelTab`, `PanelController`) and the `WerkbankAppGlobalState` extension type via `globalState.werkbankApp` / `maybeWerkbankApp`. `maybeWerkbankApp` uses the presence of `SearchQueryController` to detect that it is running in a `WerkbankApp`.
- `_internal/src/widgets`:
  - `JsonStoreProvider`: creates the store from `PersistenceConfig` and shows a placeholder until it is ready. A `SynchronousFuture` (memory) is applied synchronously.
  - `IsWarmStartProvider`: replaces `WasAliveController`/`WasAliveTracker`. It writes a timestamp every 10 s. A start within 20 s of the last timestamp is "warm", and it flips back to cold once the remainder of those 20 s has passed.
  - `GlobalStateManager`: the core (see below).
  - `Historiographer`: moved here from `persistence/`.

### Widget tree
`WerkbankApp`: `… → WerkbankAppInfo → AddonConfigProvider → JsonStoreProvider → IsWarmStartProvider → GlobalStateManager(registers Werkbank controllers) → WerkbankSettings.overwrite → UseCaseMetadataProvider → management layer → RootDescriptorFilter → RouterBuilder …`
(`PanelControllerProvider` is gone, and `AddonConfigProvider` moved up so that `GlobalStateManager` can read the addons.)

`DisplayApp`: `WerkbankEnvironmentProvider(display) → AddonConfigProvider → JsonStoreProvider → IsWarmStartProvider → GlobalStateManager(no Werkbank controllers) → DescriptorProvider(null) → management layer → UseCaseApp`.

### `GlobalStateManager` lifecycle
- `_updateControllers()` runs in `didChangeDependencies`, `didUpdateWidget` and `reassemble`, at most once per frame. It re-runs all registrations: Werkbank's under addon id `werkbank`, then each addon's under its id. For each type:
  - Duplicate types are reported as errors.
  - Removed types are disposed.
  - Added types are created and `init<T>`ed one after another. `init` has no access to other controllers, so the order doesn't matter.
  - `onUpdate` is called for **every** registration on every update. This is how addons push config such as `backgroundOptions` or `themeOptions` into a controller that outlives `AddonConfig` changes.
- `GlobalStateConfig.initialize` runs once, after the first `_updateControllers`. Since `init` already loaded persisted state, `initialize` wins over persisted state.
- Every controller's `build` wraps the child, nested in map order (first = outermost) through `WNested` with `ObjectKey(controller)` as entry key. `WNested` turns these into GlobalKeys scoped to its element, so adding, removing or reordering controllers keeps the state of the other wrappers and of the child.
- `GlobalStateManager.of(context)` provides the `GlobalState` (internal). Addons use `AddonAccessor.globalStateOf`.
- The store each controller gets is prefixed with `'<addonId>:'`, so the effective shared-prefs key is `<addonId>:<jsonStoreKey>`.

## Design decisions

- **Lookup by type, unique per app.** This matches how transient/retained use case state entries are keyed. `init<C>` receives the registered type so that generic helpers (`ValueGlobalStateController`) can create one InheritedWidget type per registration. That avoids rebuilding all dependents when any one value changes, which was the "too many rebuilds" fix in a991211.
- **Registration is re-run instead of using a one-time factory.** The old `controllerMapFactory` ran once at startup, so hot reload or a changed `AddonConfig` couldn't add controllers or feed them new data. The old `AcknowledgedControllerImpl` even had a TODO about this. Now `register` is idempotent: create once, `onUpdate` every time.
- **`GlobalStateController` is not a `ChangeNotifier`; `ChangeNotifierGlobalStateController` is.** The base went back and forth. No commit message says why it was first removed, so this is reconstructed from the code. Until d822bdb (2025-12-21), `GlobalStateController`/`PersistentController` extended `ChangeNotifier`, and persistence was triggered by `notifyListeners({bool hasJsonChanged = true})`. When panel sizing was migrated (5402720, the day before), `PanelController` had to forward its inner notifiers, including the panel animations, into `notifyListeners` (`Listenable.merge([...]).addListener(notifyListeners)`, never removed) with `// TODO: This updates too often, find a better way.`. Every animation tick caused a JSON write. d822bdb then did three things together:
  1. It separated the persistence trigger from UI notifications (`jsonChangedListenable`).
  2. It turned the base into a plain abstract class.
  3. It added `ValueNotifierGlobalStateController extends ValueNotifier implements GlobalStateController`, which is only possible if the base doesn't extend `ChangeNotifier`, because Dart has single inheritance.

  The next commit, e708884, removed the forwarding from `PanelController` and `SearchQueryController`. 7ecb43c then made the base extend `ChangeNotifier` again to remove the `with ChangeNotifier` boilerplate, rebuilt the `ValueNotifier` variant as `ValueGlobalStateController<T>`, and let `jsonChangedListenable` default to `this`, which removed `SelfListeningPersistedGlobalStateControllerMixin`. The cost was that `PanelController` and `SearchQueryController` became `ChangeNotifier`s that never notify, and every future controller with fine-grained notifiers (e.g. several `ValueListenable`s) would too. A public `addListener` that never fires is a silent trap. So the base is a plain class again: it is the registry's lifecycle contract (`init`/`build`/`dispose`), and observability is the subclass's business. The convenience moved into `ChangeNotifierGlobalStateController`, and `SelfListeningPersistedGlobalStateControllerMixin` is back, so `jsonChangedListenable` stays abstract and type-safe. Rejected alternatives:
  - A `jsonChangedListenable => this` default with a runtime `Listenable` assert: not type-safe.
  - Making the persisted mixin itself a `ChangeNotifier` (`on ChangeNotifier` or by delegation): the persisted controllers are exactly the ones whose UI may listen to inner notifiers.
  - A `PersistedGlobalStateController extends ChangeNotifierGlobalStateController with PersistedGlobalStateControllerMixin` base: covers the common case, but every persisted `ValueGlobalStateController` (which will be common after the migration) would need the override again.

  The real problem with the mixin was its name length, see [Renaming `GlobalStateController` to `Store`](#renaming-globalstatecontroller-to-store).
- **Controllers may build widgets** (`build`, 365ba31). A controller can provide inherited widgets, animation tickers (`registerWithTickerProvider`) etc. without a separate management-layer entry. The order of the wrappers is undefined on purpose, so controllers must talk to each other through `GlobalState`, not through the widget tree. Dropping `build` in favor of a generic per-type `InheritedNotifier` + `watch<T>` from the manager was considered and rejected:
  - Controllers stay self-contained: the controller and the inherited widget it needs are one class, so it can offer typed, fine-grained `watch…` methods. `ValueGlobalStateController.watch` returns the value and only rebuilds on change. `AccessibilityController` holds one `ValueNotifier` per field and builds an `InheritedModel` inside a `ListenableBuilder` on their `Listenable.merge`, with one `watch…` method (aspect) per field. A generic `watch<T>` only gives the controller and rebuilds dependents on any notification.
  - A generic `watch<T>` doesn't fit the `GlobalState` extensions (`globalState.background`, …): users would have to name the controller type, e.g. `access.watchGlobalStateOf<BackgroundController>(context)`. A `watch` method on the controller that delegates to the manager's inherited widget would need that widget type in `global_state` (`global_state` can't depend on `_internal/src/widgets`, which depends on it).
  - `build` gets `GlobalStateControllerBuildData` with all controllers.
  - Limitation: `build` is built above `WerkbankSettings.overwrite`, the `MaterialApp` and all layers, so its context has no Werkbank theme, localizations or `WerkbankSettings`. Widgets that need those stay "appliers" in layer entries (`BackgroundApplier`, `WerkbankThemeApplier`). `build` is for inherited widgets that publish the controller's state.
  - Tickers don't need `build`: `registerWithTickerProvider` gives a `TickerProvider` (the manager's `TickerProviderStateMixin`).
- **No `GlobalState` in `init`.** Init order is undefined and controllers can be added later, so a controller in `init` could see uninitialized controllers or miss later ones. `init` therefore gets `GlobalStateControllerInitData` without `GlobalState`. Other controllers are available in `build` (`GlobalStateControllerBuildData`) and to widgets, where the snapshot is refreshed on every rebuild of the manager. A live view of the controller map is not needed.
- **Writes are debounced in the mixin**, not in the store. Every notification used to JSON-encode and call `setString`. On Linux, `shared_preferences` rewrites the whole prefs file synchronously on each set (`writeAsStringSync` in `_writePreferences`), so a panel drag or typing in the search rewrote it many times per second. The mixin waits 500 ms after the last notification. There is no hook before a hot restart, so that window is accepted as loss.
- **Controllers are public API, including their plumbing.** `werkbank_app_global_state` and the addon controllers are exported, e.g. to set up a `WerkbankApp` for a presentation through `GlobalStateConfig.initialize`. Members like `SearchQueryController.focusNode`/`.textEditingController`, `PanelController.wPanelController` (`WPanelController` is exported by `components`) and `SectionsController.addAndOrderSections` stay public on purpose. The persistence hooks are `@visibleForOverriding`, and `init`/`build`/`dispose` are `@protected`.
- **Persistence is separate from global state.** `PersistenceConfig` only decides *where* JSON goes. `GlobalStateConfig` decides *initial state* and warm-start behaviour. They were split in 83c8a85. The JSON keys were moved out of the register functions into the controllers (`jsonStoreKey`, b3d6200), and the prefixing by addon id avoids collisions between addons.
- **Stored JSON is structured, not a string.** Controllers return `Object?`, and the store encodes it. Loading is lenient: ignore what doesn't match. There are no migrations, which matches the old "not backwards compatible on purpose" stance.
- **Warm vs. cold start** is a first-class input to loading (`tryLoadFromJson(isWarmStart:)`). For example, the search query and the restored route are only restored on warm starts (hot restart, quick reload). `alwaysTreatLikeWarmStart` makes this deterministic in tests.
- **Errors go to `Zone.current.handleUncaughtError`** (bbf6416) instead of `debugPrint`, so they show up in Werkbank's error handling and in tests.
- **Components become controlled.** `WTabView` became stateless (`index`/`onIndexChanged`). `WResizablePanels` takes a `WPanelController` made of plain `ValueNotifier`s (widths and expanded flags), and the animation/layout logic moved into `_internal/panel_layout_handler.dart`. The app owns the state in `PanelController`/`PanelTabController`, which persist it.
- **Addon state moves into the addons.** "Acknowledged" was core Werkbank state on `main` and is now registered by `AcknowledgedAddon` itself (controller + root-descriptor tracker + visit tracker as applicationOverlay entries). Background, theming and Werkbank theme replaced their `*Manager` widgets with controllers + `*Applier` widgets.
- **`WerkbankTheme` → `WerkbankThemeData`** (theme extension) frees the name `WerkbankTheme` for the light/dark/system enum of the Werkbank theme addon. Theme names in the selector are now localized (`addons.werkbank_theme.themes.*`).

## Design revisions under consideration

### Renaming `GlobalStateController` to `Store`
Every variant name repeats `GlobalStateController`, which makes names like `SelfListeningPersistedGlobalStateControllerMixin` (48 characters) unwieldy. Idea: keep the concept, but give the unit a short name. "Global state is made of stores." `Store` is the common term (MobX, Pinia, Redux) for a long-lived object that owns a slice of app state, notifies and optionally persists.

| Today | Proposal |
|---|---|
| `GlobalStateController` | `Store` |
| `ChangeNotifierGlobalStateController` | `ChangeNotifierStore` |
| `ValueGlobalStateController<T>` | `ValueStore<T>` |
| `PersistedGlobalStateControllerMixin` | `PersistedStoreMixin` |
| `SelfListeningPersistedGlobalStateControllerMixin` | `SelfListeningPersistedStoreMixin` |
| `NotifiablePersistedGlobalStateControllerMixin` | `NotifiablePersistedStoreMixin` |
| `GlobalStateControllerRegistry` | `StoreRegistry` |
| `GlobalStateControllerInitData` / `GlobalStateControllerBuildData` | `StoreInitData` / `StoreBuildData` |
| `Addon.registerGlobalStateControllers` | `Addon.registerStores` |
| `BackgroundController`, `HistoryController`, … | `BackgroundStore`, `HistoryStore`, … |
| `global_state/` subpack | `store/` (or keep `global_state/`) |

Persistence renames, so that "store" means only one thing ("a store holds state, a storage writes it"):

| Today | Proposal |
|---|---|
| `JsonStore` | `JsonStorage` |
| `MemoryStore` | `MemoryStorage` |
| `SharedPreferencesStore` | `SharedPreferencesStorage` |
| `PersistenceConfig.createJsonStore` | `PersistenceConfig.createJsonStorage` |
| `GlobalStateControllerInitData.jsonStore` | `StoreInitData.jsonStorage` |
| `PersistedGlobalStateControllerMixin.jsonStoreKey` | `PersistedStoreMixin.storageKey` |
| `JsonStoreProvider` (internal) | `JsonStorageProvider` |

The collection, config and manager. Two options:
- Keep `GlobalState` (with `get<C>`/`maybeGet<C>`), `GlobalStateConfig`, `GlobalStateManager` and `AddonAccessor.globalStateOf`. "Global state" stays the umbrella term and these appear rarely.
- Rename them to the store vocabulary: `GlobalState` → `Stores` (`stores.background`, `stores.werkbankApp.history`, `initialize: (stores) => …`, `access.storesOf(context)`), `GlobalStateConfig` → `StoreConfig` (`WerkbankApp.storeConfig`), `GlobalStateManager` → `StoreManager`. `StoreConfig` could be read as the config of a single store; `StoresConfig` would avoid that but reads worse.

Drawbacks:
- `Store` is a generic name exported from `werkbank.dart` and may collide with redux's or mobx's `Store` in a user's file (unlikely in Werkbank setup files; solvable with `hide`/prefixes).
- It requires the persistence renames above.
- Large mechanical rename across the branch, docs and this file.

Optionally, mixins could describe behaviour instead of repeating the type, e.g. `SelfListeningPersistedStoreMixin` → `PersistOnNotifyMixin`.

Alternatives considered: `GlobalController` (only saves 5 characters per name), `Model` (generic, confusable with `InheritedModel` and MVVM), `Service` (`BackgroundService` sounds like an OS service; implies behaviour, not state), anything with `App` (in Werkbank "app" means the use case's app: `AppConfig`, `UseCaseApp`), `Settings` (too narrow; `WerkbankSettings` exists).

### Keeping addon config out of controllers
`LocaleController`, `BackgroundController` and `ThemeController` copy the available options from their addon into the controller (`updateLocales`/`updateBackgroundOptions`/`updateThemeOptions` via `onUpdate`) and keep the selection valid against that copy. That causes several problems:
- Two copies have to be kept in sync, and the controller has to notify when the copy changes, not only when the selection does. Otherwise the selector dropdowns show outdated options (fixed in `LocaleController.updateLocales` by comparing the lists; `ThemeController`/`BackgroundController` still have the bug).
- Persisted state is loaded in `init`, before the options are known, so it has to be kept aside until the first `onUpdate` (`LocaleController._loadedLanguageTag`).
- Removing an option (an edit plus hot reload, switching `AddonConfig`s) overwrites the stored selection for good.
- Because options and selection are both state, the controllers can't be `ValueGlobalStateController`s with a fine-grained `watch`. An `InheritedModel` would work, but is overkill just to watch a copy of the config.

Idea: options are addon config, not controller state. The controller only holds the user's selection, and readers resolve it against the addon's options.
- `LocaleController extends ValueGlobalStateController<Locale?>`, `BackgroundController`/`ThemeController extends ValueGlobalStateController<String?>` (option name), persisted. `null` means "default".
- Setting a value that isn't among the options is allowed. It is stored, but resolves to the fallback while the option is missing, and takes effect again once it comes back.
- The resolution lives in the controller as a method that takes the options, e.g. `Locale resolve(Locale? selected, List<Locale> availableLocales)` (the selected locale if available, otherwise `availableLocales.first`). Fallbacks: locale → first locale, theme → first option (as today), background → use case default (as for `null` today).
- The addon passes only the data to its widgets, not `this`, as `LocalizationsApplier(localizationsDelegates: …)` already does. The layer and section builders are closures in the addon, so they are rebuilt with the current addon instance when the `AddonConfig` changes. A widget then does `controller.resolve(controller.watch(context), locales)`. Code outside the addon (third-party addons, tests) can get the options through `access.addonByIdOf(context, addonId)` (needs a cast).
- `BackgroundApplier`/`BackgroundDropdown` get `backgroundOptions` as a parameter. The applier needs it anyway to resolve a `NamedBackgroundOption` from the use case metadata (today `controller.backgroundOptionByName`). A name → option map could be built once in the addon's constructor.
- Selectors must show the resolved value, since a `WDropdown` whose value matches no item breaks.
- `Locale` has no parser for language tags, so it would be persisted as a map (`languageCode`/`scriptCode`/`countryCode`).

For it:
- No copy to keep in sync, no notify-on-options-change, no load-before-options workaround.
- A preference survives options that are missing for a while.
- Fine-grained `watch` through `ValueGlobalStateController`.
- Most of todo 8 disappears: there's nothing to validate on set, and the "should `updateThemeOptions` notify?" question goes away with the method.

Against it:
- Stored and effective value differ. `controller.value` may be an option that isn't offered, so readers must always resolve, ideally only through the controller's `resolve`.
- A typo in `GlobalStateConfig.initialize` silently falls back instead of failing.

Open question: remove `onUpdate`? These three controllers are its only callers, and the planned `OrderingManager` migration (feeding `fixedOrder` through `onUpdate`) would follow the same pattern instead. Either drop it from `GlobalStateControllerRegistry` (simpler API, and the design decision "Registration is re-run instead of using a one-time factory" would need rewording), or keep it for third-party addons that really need to push config into a controller.

## Migrated state

| Controller | Registered by | Store key (effective) | On `main` | Notes |
|---|---|---|---|---|
| `HistoryController` | Werkbank | `werkbank:history` | `history` | Format changed: `{path: iso}` map, one entry per path (dedup), max 100 |
| `SearchQueryController` | Werkbank | `werkbank:search_query` | `search_query` | Owns `TextEditingController` + `FocusNode`, stored as a plain string, restored only on warm start |
| `SectionsController` | Werkbank | `werkbank:pane_tabs` | `panel_tabs` | Was `PanelTabsController`. Can read the legacy `{tabs: …}` wrapper, but the key changed anyway. Legacy `use_case`/`info` tab keys are no longer read |
| `PanelTabController` | Werkbank | `werkbank:panel_tab` | (not persisted) | New: selected configuration panel tab |
| `PanelController` | Werkbank | `werkbank:panel` | (not persisted) | New: panel widths and expanded state |
| warm-start timestamp | `IsWarmStartProvider` | `werkbank:is_warm_start_timestamp` | `was_alive` | Raw store, not a controller |
| `AcknowledgedController` | `AcknowledgedAddon` | `acknowledged:acknowledged` | `acknowledged` | Format changed: `{path: {firstPresent, hasBeenVisited}}`, only use cases |
| `BackgroundController` | `BackgroundAddon` | `background:background` | (not persisted) | New persistence of the selected background |
| `ThemeController` | `ThemingAddon` | `theming:theme` | (not persisted) | New persistence of the selected use case theme |
| `WerkbankThemeController` | `WerkbankThemeAddon` | `werkbank_theme:werkbank_theme` | `werkbank_theme` | Was a raw string, now JSON |
| `ReportController` | `ReportAddon` | `report:report` | `report` | Same format, now stored as JSON object instead of string |
| `AccessibilityController` | `AccessibilityAddon` | `accessibility:accessibility` | (not persisted) | Was `AccessibilityManager`. One `ValueNotifier` per field, `InheritedModel` with a `watch…` method per field. `semanticsMode` and `simulatedColorBlindnessType` are only restored on warm starts |
| `LocaleController` | `LocalizationAddon` | `localization:locale` | (not persisted) | Was `LocalizationManager`. Stores the language tag, which is resolved against `LocalizationAddon.locales` in `updateLocales` (`onUpdate`). An unknown or missing locale falls back to the first one. Setting a locale that isn't available throws |

Not migrated yet: `HotReloadEffectManager`, `ColorPickerManager`, `OrderingManager` and `PageTransitionEnablerManager` (see [Todo](#migration-of-remaining-state)). `ThemingAddon` still has its old management entry commented out.

## Other changes in the branch
- `Addon.registerGlobalStateControllers` added, `Addon.controllerMapFactory` removed.
- `AddonAccessor.globalStateOf(context)` added. The persistence getters on `MaybeWerkbankAppAccessor`/`WerkbankAppOnlyAccessor` were removed.
- `WerkbankApp` and `DisplayApp` gained `persistenceConfig` and `globalStateConfig`. `DisplayApp.singleUseCase` forwards both.
- `DisplayApp` now waits for the `JsonStoreProvider` (synchronously for memory) and has a `GlobalStateManager`.
- Recent history / acknowledged home components got empty-state texts (`noUseCasesVisited`, `noNewUseCases`). The theming selector has a `noTheme` text.
- `ListenableSubscription` / `Listenable.listen` were added to `utils/`.
- `WNested` / `WNestedEntry` were added to `components/`. `AddonLayerBuilder` uses it with `ValueKey(FullLayerEntryId)` keys, so layer entries keep their state when entries are added, removed or reordered (e.g. on an `AddonConfig` change or hot reload). Before, every entry whose position shifted lost its state. `addon_api` now depends on `components`.
- Tests `acknowledged_use_cases_test.dart`, `panel_tabs_persistant_data_test.dart` and `werkbank_history_test.dart` were removed together with the code they tested. `report_persistant_data_test.dart` was renamed to `report_data_test.dart`. The `WerkbankApp` accessor test was re-enabled.

## Breaking changes so far

### Persisted data (old settings are not restored)
All keys changed because of the `<addonId>:` prefix, and several formats changed. After updating, users lose:
- **Navigation history** (`history` → `werkbank:history`, new format). This also means the first start after the update is never treated as warm (`was_alive` → `werkbank:is_warm_start_timestamp`), so the last route and search query are not restored once.
- **Section order and hidden sections** in the configuration panel (`panel_tabs` → `werkbank:pane_tabs`). Note that the new key is also misspelled relative to the old one, `pane` vs `panel`.
- **Acknowledged ("recently added") state** (`acknowledged` → `acknowledged:acknowledged`, new format). On the first start after the update, all existing use cases count as "first startup" and are marked as visited, so nothing shows up as new.
- **Werkbank theme choice** (`werkbank_theme` raw string → `werkbank_theme:werkbank_theme` JSON). Falls back to system.
- **Accepted reports** (`report` → `report:report`). Already accepted changelog/feature reports show up again, and `firstTimeReportAddonWasExecuted` is reset. That changes which `NewContentReport`s count as "added recently".
- Search query (`search_query` → `werkbank:search_query`). Only relevant on warm starts anyway.
- The old keys stay as orphans in shared prefs. Nothing cleans them up.

### Public API
- `persistence/` barrel: removed `PersistentController`, `WerkbankPersistence` (+ `WerkbankPersistencePhase`, `PersistenceInitializing`, `PersistenceReady`, `PersistencePhaseWidgetBuilder`, `ControllerMapFactory`), `HistoryController` (old interface), `HistoryControllerImpl`, `WerkbankHistory`, `WerkbankHistoryEntry`, `Historiographer`, `AcknowledgedController`, `AcknowledgedControllerImpl`, `AcknowledgedDescriptors`, `AcknowledgedDescriptorEntry`, `AcknowledgedTracker`, `SearchQueryController` (old, moved and changed), `SearchQueryPersistentData`, `PanelTabsController`, `PanelTabsPersistentData`, `TabSectionData`, `PanelTab` (moved to `werkbank_app_global_state`), `WasAliveController`, `WasAlivePersistentData`, `WasAliveTracker`.
- `Addon.controllerMapFactory` removed (it was `@experimental`).
- Accessors removed: `MaybeWerkbankAppAccessor.maybeHistoryOf`, `.maybeAcknowledgedController`, `.maybePersistentControllerOf<T>`; `WerkbankAppOnlyAccessor.historyOf`, `.acknowledgedController`, `.persistentControllerOf<T>`. The replacement is `globalStateOf(context)` + extensions. `AcknowledgedController` (+ its `GlobalState` extension `acknowledged`/`maybeAcknowledged`) is exported by the acknowledged addon.
- `BackgroundAddon.initialBackgroundOptionName` removed. Use `GlobalStateConfig.initialize` + `globalState.background`. `BackgroundManager` removed, `BackgroundController` added.
- `ThemingManager` removed, `ThemeController` added.
- `WerkbankThemeAddon.lightThemeName` / `darkThemeName` / `systemThemeName` removed. Replaced by the `WerkbankTheme` enum + `WerkbankThemeController`.
- Theme extension class `WerkbankTheme` renamed to `WerkbankThemeData`, which affects `getThemeData`, `context.werkbankTheme` and `WerkbankSettings.werkbankThemeOf`. The name `WerkbankTheme` is now an enum.
- Components: `WResizablePanels` requires a `controller: WPanelController`. `PanelController` (component), `PanelControllerProvider`, `PanelLayoutHandler` and `panel_utils.dart` were removed from the public API. `WTabView.initialIndex` was replaced by required `index` + `onIndexChanged`, and the widget is now stateless.
- The `AddonConfigProvider` position in the `WerkbankApp` tree moved up. Code shouldn't rely on this, but it's a change.

## Todo

### Bugs / correctness
- [x] 1: `JsonStoreProvider._initJsonStore` calls `RendererBinding.instance.deferFirstFrame()` only *after* awaiting the store and immediately allows it again, so the empty first frame is no longer prevented. On `main`, the deferral was in `initState`. Defer before the `await` (only for non-synchronous futures). Fixed: it defers before the `await` and allows the frame in a `finally`, with a `mounted` check before `setState`.
- [x] 2: `IsWarmStartProvider`: `setState` in a `Future.delayed` callback without a `mounted` check. The future isn't cancellable either. Fixed: it uses a `Timer` that is cancelled in `dispose`.
- [x] 2b: `IsWarmStartProvider` flipped to cold after `difference` (the time since the last timestamp) instead of the remainder of the 20 s window. Fixed: it computes the remaining time in the window, treats the start as warm if that is positive, and runs the timer for it.
- [x] 3: `GlobalStateManager._updateControllers`: if `createController` throws, `_controllersByType[type]!` in the init loop and in the `onUpdate` loop crashes. `onUpdate` is also called for duplicate registrations and is not wrapped in try/catch. Fixed: only successfully created controllers are initialized, `onUpdate` runs once per registered type (the first registration wins) and is wrapped in try/catch. A controller whose creation failed is retried on the next update, which reports the error again.
- [x] 4 (won't fix): `_InheritedGlobalState.updateShouldNotify` is always true because `build` creates a new `GlobalState`. That is harmless: `GlobalStateManager` doesn't listen to its controllers, so it only rebuilds on hot reload, on `AddonConfig` changes or when its parent rebuilds, and many widgets rebuild then anyway. Always notifying also guarantees that dependents never keep a `GlobalState` snapshot that misses newly added controllers. If it ever matters, the cache could be replaced only when `_updateControllers` added or removed a type, which needs no deep comparison.
- [x] 5: `GlobalStateManager` removes types without catching errors in `dispose`, and `_subscriptionsByType` is never filled, so `_subscriptionsByType[type]!.cancel()` would throw on removal of any type. Remove the map or fill it. Fixed by removing it: it is a leftover from before 365ba31, when the manager subscribed to each controller's `jsonChangedListenable` itself. That subscription now lives in `PersistedGlobalStateControllerMixin`, so the manager has nothing to store there. Removal now uses the return value of `_controllersByType.remove` and catches errors from `dispose`.
- [x] 6: The `GlobalState` given to a controller in `init`/`build` is a snapshot copy, so controllers registered later are missing from it. Fixed by removing it from `init` (`GlobalStateControllerInitData`). The `build` snapshot is recreated on every build of the manager, which also happens when controllers are added.
- [x] 7: `WerkbankThemeApplier` (management layer) uses `SettingsControlSection.access`. Use `ManagementLayerEntry.access`. Also remove the `WerkbankTheme.system || _` default pattern.
- [ ] 8: `BackgroundController` / `ThemeController`: prevent setting an invalid option name (`// TODO: Prevent setting to invalid option.`). A persisted name that no longer exists is only corrected on the next `update*Options`. Decide whether `updateThemeOptions` should notify (`// TODO: Should we notify listeners here?`). It must, or the selector shows outdated options. See [Keeping addon config out of controllers](#keeping-addon-config-out-of-controllers), which would make this todo obsolete.
- [ ] 9: `ReportController`: `firstTimeReportAddonWasExecuted` is only persisted once a report is accepted (pre-existing on `main`). Also refactor `tryLoadFromJson` (`// TODO: Refactor this`) to report errors consistently with the other controllers, and rename `persistentData` (`// TODO: Rename`).
- [ ] 10: `SectionsController.addAndOrderSections` notifies, and therefore writes to prefs, on every call (`// TODO: Only notify when new are added?`).
- [ ] 11: Werkbank's own controllers are stored under the `werkbank:` prefix, so an addon with id `werkbank` would collide with them and with `is_warm_start_timestamp`. Reserve the id or use a different prefix scheme.

### API design / open questions (from TODOs)
- [x] `GlobalStateManager.build`: decide on the `KeyedSubtree` GlobalKey safeguard (`// TODO: remove?`) and whether to use a copy of the `nested` package for nesting builders, also for addons. The `nested` package was rejected: it matches its children by position, so children with local keys lose their state when they move, and it had bugs (stale injected child after a hidden child is shown again, `_parent` not reset on reparenting, `!` on a nullable child). Both `GlobalStateManager` and `AddonLayerBuilder` now use the `WNested` component (`components/src/w_nested.dart`), which wraps each entry in a `Builder` with a GlobalKey made from its element and the entry's local key, and the child in one made from its element. The separate safeguard keys are gone.
- [ ] `AddonAccessor.globalStateOf`: does it belong on `AddonAccessor`? (`// TODO: Does this belong here?`)
- [ ] `GlobalState`: keep both `get` and `maybeGet` extension getters, or only one? (`global_state.dart`). Naming is inconsistent today, e.g. `maybeWerkbankThemeChoice` vs `werkbankTheme`, and `ThemeController.availableThemOptions` has a typo.
- [x] `GlobalStateControllerRegistry`: rename the type parameter `T` → `C` for consistency with `init<C>`.
- [ ] Simplify the variants:
  - [x] Make `GlobalStateController` a plain class again and move `ChangeNotifier` into `ChangeNotifierGlobalStateController`. Keep `jsonChangedListenable` abstract and use `SelfListeningPersistedGlobalStateControllerMixin` for `Listenable` controllers. The common case is `extends ChangeNotifierGlobalStateController with PersistedGlobalStateControllerMixin, SelfListeningPersistedGlobalStateControllerMixin`.
  - [ ] `NotifiablePersistedGlobalStateControllerMixin` (unused): drop it, or keep it for "persist without notifying the UI". The old TODO asked for a variant that also implements `Listenable`, which is now moot.
  - [x] Rebuild `ValueNotifierGlobalStateController` as `ValueGlobalStateController<T> extends ChangeNotifierGlobalStateController implements ValueListenable<T>`, and resolve the cast TODO by giving `_InheritedValue` the value type as a second type parameter (`_InheritedValue<C, T>`).
  - [ ] `ValueGlobalStateController`: use it wherever it fits (`// TODO: Use wherever possible.`), e.g. for `PanelTabController`, `WerkbankThemeController`, `HotReloadEffectManager` and `PageTransitionEnablerManager`.
  - [x] (won't do) Let `GlobalStateManager` provide a per-registered-type `InheritedNotifier` for every controller. Rejected together with removing `build`, see [Design decisions](#design-decisions).
- [x] `PersistenceConfig`: the two leftover comments about initializations and `treatAsWarmStart` are outdated now that `GlobalStateConfig` covers them. Remove them.
- [ ] `SectionsController.jsonStoreKey` is `'pane_tabs'` (`// TODO: Change key?`). Compatibility is broken anyway, so pick a clean key such as `sections` and drop the `_legacyTopLevelKey` handling.
- [ ] `AcknowledgedAddon`: move the trackers to the management layer? (`// TODO: Move to management layer?`).
- [x] Make `AcknowledgedController` and its `GlobalState` extension public, so it can be set up with `GlobalStateConfig.initialize`. It moved from `src/_internal/` to `src/` of the addon.
- [ ] `AcknowledgedController`: add something like `markAsNew(path)`, so `GlobalStateConfig.initialize` can make use cases show up as new (e.g. to demo the "recently added" home page component). Today the first start marks every existing use case as visited, and the public methods can only add use cases or mark them as visited.
- [x] `DisplayApp.singleUseCase` doesn't accept or forward `globalStateConfig`.
- [ ] `_internal/src/routing/subpack.yaml` has a new unwanted dependency on `werkbank_app_global_state` (TODO there).
- [ ] Decide whether `PanelController` (global state) and `WPanelController` (component) names are clear enough next to each other. `WPanelController` is exported through the `components` barrel. It can't be replaced by `PanelController`, because `components` must not depend on `werkbank_app_global_state` (which depends on `components`), and `WResizablePanels` is used standalone too (the `WResizablePanels` use case in `werkbank_werkbank`). Option: `PanelController ... implements WPanelController`, so it can be passed to `WResizablePanels` directly and the nested `wPanelController` disappears. Make the default panel widths configurable or move them to constants.

### Migration of remaining state
These are all management-layer `StatefulWidget` + `_Inherited*` + static `xOf`/`setX` managers (found with `class \w+Manager extends` in `addons/`). With the current API, every one of them fits the common case `extends ChangeNotifierGlobalStateController with PersistedGlobalStateControllerMixin, SelfListeningPersistedGlobalStateControllerMixin`, or a plain `extends ChangeNotifierGlobalStateController` without persistence. The single-value ones (hot reload effect, page transition, ordering) could also use `ValueGlobalStateController<T>`. None needs `Notifiable…`. A manager with several independently watched fields can follow `AccessibilityController` instead (plain `GlobalStateController` with one `ValueNotifier` per field, their `Listenable.merge` as `jsonChangedListenable`, and an `InheritedModel` in `build`). Widgets that only exist to provide something into the tree stay as layer-entry "appliers", like `BackgroundApplier` and `WerkbankThemeApplier`. They can't move into `GlobalStateController.build`, because that is built above `WerkbankSettings.overwrite` and the layers.
- [x] `AccessibilityManager` → `AccessibilityController` (`accessibility/src/accessibility_controller.dart`): a plain `GlobalStateController` with `PersistedGlobalStateControllerMixin`. Each of the 8 fields is a public `ValueNotifier`, which widgets set directly. `build` provides an `InheritedModel` (one aspect per field) inside a `ListenableBuilder` on the merged notifiers, read through `watchTextScaleFactor(context)` etc., so dependents only rebuild when their field changes. All fields are saved. `semanticsMode` and `simulatedColorBlindnessType` are only restored on warm starts. `GlobalState` extension: `accessibility`/`maybeAccessibility`. The management layer entry is gone.
- [x] `LocalizationManager` → `LocaleController` (`localization/src/locale_controller.dart`): ChangeNotifier + persisted, like `ThemeController`, registered with `onUpdate: (c) => c.updateLocales(locales)`. The loaded language tag is only resolved in `updateLocales`, which also resets an invalid selection to the first locale. The `selectedLocale` setter throws an `ArgumentError` for locales that aren't available. `GlobalState` extension: `locale`/`maybeLocale`. `LocaleSelector` reads the locales from the controller, and the management layer entry is gone.
- [ ] `HotReloadEffectManager` (`hot_reload_effect/src/hot_reload_effect_manager.dart`) → ChangeNotifier + persisted (`enabled`).
- [ ] `OrderingManager` (`ordering/src/_internal/ordering_manager.dart`) → ChangeNotifier + persisted (`OrderOption`). Feed `fixedOrder` through `onUpdate`. Keep an applier in the management layer that provides `WerkbankSettings(orderOption: …)`.
- [ ] `PageTransitionEnablerManager` (`page_transition/src/page_transition_addon.dart`) → ChangeNotifier + persisted (`enabled`). Keep an applier that provides `PageTransitionOptions`.
- [ ] `ColorPickerManager` (`color_picker/src/_internal/color_picker_manager.dart`) → ChangeNotifier, **not persisted**. `selectedColor` changes on every mouse move and `enabled` is a transient mode. Alternatively, leave it as a widget: it has no reason to be accessible from `GlobalStateConfig.initialize`.
- [ ] Check the remaining addons without a `*Manager` (debugging, viewer, constraints settings, …) for state that should be global or persisted.
- [ ] `ThemingAddon`: remove the commented-out management layer entry.
- [ ] `GlobalStateConfig`: "Add more places where global state is used" in the docs.

- [ ] Add an optional `int get jsonVersion` to `PersistedGlobalStateControllerMixin`. The stored JSON is wrapped with the version, and a stored version that doesn't match is discarded instead of being parsed. Decide on this before the release, since adding the wrapper later breaks stored data again.

### Documentation
- [ ] Document `Addon.registerGlobalStateControllers`.
- [ ] Document `GlobalStateControllerRegistry`, including where to get an instance.
- [ ] Document `GlobalStateControllerInitData` and `GlobalStateControllerBuildData`.
- [ ] Document the `GlobalStateController.build` super-call requirement and summarize the variants and when to use which.
- [ ] Document `NotifiablePersistedGlobalStateControllerMixin` and `ValueGlobalStateController`. (`SelfListeningPersistedGlobalStateControllerMixin` and `ChangeNotifierGlobalStateController` have short docs.)
- [ ] Document `JsonStore`, `MemoryStore` and `SharedPreferencesStore`.
- [ ] Document `persistenceConfig` and `globalStateConfig` on `WerkbankApp` and `DisplayApp`.
- [ ] Write a doc topic in `packages/werkbank/doc/` ("Writing Your Own Addons" or a new "Managing Global State" page) and update the existing addon docs that mention managers or persistence.
- [ ] Update `.claude/CLAUDE.md`: the persistence, `Addon` API, accessor and bootstrap sections still describe `WerkbankPersistence`, `PersistentController` and `controllerMapFactory`.

### Changelog / release
- [ ] Finish the `0.20.0` CHANGELOG entry (TODOs inside). List the API breaks above, give the replacement for the removed accessors (`globalStateOf(context)` + extensions), mention `persistenceConfig`/`globalStateConfig`, the `WerkbankThemeData` rename, the `WTabView`/`WResizablePanels` API changes, and that persisted settings are reset once.
- [ ] Optionally remove the orphaned old shared-prefs keys (`history`, `panel_tabs`, `acknowledged`, `werkbank_theme`, `report`, `search_query`, `was_alive`) on startup.

### Tests
- [ ] The removed tests (history, panel tabs/sections, acknowledged) have no replacement. Add round-trip tests for the new controllers' `toJson`/`tryLoadFromJson` and a `GlobalStateManager` test (registration, `onUpdate`, add/remove on `AddonConfig` change, error isolation, `initialize` order).
- [ ] Run the tests and `subpack_analyzer` across the workspace. The analyzer (via the Dart MCP server) is clean for `packages/werkbank`, `apps/werkbank_werkbank` and `example/example_werkbank`, apart from the `flutter_style_todos` infos for the TODOs listed here, two `lines_longer_than_80_chars` in `persistence_config.dart` (the outdated comments above) and a `comment_references` info in `global_state_config.dart:51` (`[SearchQueryController]` isn't doc-imported).
