# Subpack checks as analyzer rules — handoff

The goal is an analyzer-rule version of the `subpack_analyzer` package: the
subpack violations that the CLI reports today should appear as diagnostics in the
editor, anchored to the offending import, and update as the code and the
`subpack.yaml` files change.

These notes only cover the plugin-side plumbing. The subpack semantics
themselves are not described here — `packages/subpack_analyzer` is the source of
truth for those and is worth reading first.

## Starting point

`werkbank_lints` is already an `analysis_server_plugin` plugin. `lib/main.dart`
registers the rules, each rule extends `AnalysisRule` and reports through
`reportAtNode` / `reportAtToken`. Three ordering rules exist as examples.

`lib/src/utils/analysis_options_config.dart` is the existing precedent for
pulling configuration into a rule. `AnalysisOptionsConfig<T>` resolves the
`analysis_options.yaml` file that applies to the analyzed file, merges everything
reachable through `include:` into it, and caches the parsed result per options
file. The caching matters because a rule is instantiated once in
`WerkbankLintsPlugin.register` and that one instance serves every analyzed
library, while `registerNodeProcessors` runs once per library. Anything that
parses files on behalf of a rule needs the same treatment, only more so.

## What transfers from the CLI and what does not

The model and rule-evaluation layers of `subpack_analyzer` are the valuable part
and should be reused rather than reimplemented. The surrounding layers do not
transfer:

- `lib/src/directive_extractor.dart` reads files with `dart:io` and parses them
  itself. In a rule the AST is already handed to you, and file access has to go
  through the analyzer's resource provider so that unsaved editor buffers are
  visible. A `subpack.yaml` being edited right now is exactly the case that
  matters.
- The CLI walks the whole package eagerly per run. A rule is invoked per library,
  so the package-wide structure has to be built once and cached, keyed by package
  root.
- `SubpackError` and its subclasses produce formatted strings with terminal
  links. Diagnostics need an offset instead — report at the import's URI node so
  the squiggle lands on the import.

If the rules live in `werkbank_lints`, that package would need a dependency on
`subpack_analyzer`, which currently dev-depends on `werkbank_lints`. Pub ignores
dev dependencies of non-root packages, so this probably resolves, but verify it
before committing to that layout. A separate package under `packages/` that
depends on both is the other option.

## Locating and reading the `subpack.yaml` files

All public API, no implementation imports needed.

`RuleContext.package` gives a `WorkspacePackage?`
(`package:analyzer/workspace/workspace.dart`) with `Folder get root`, plus
`contains(Source)` and `isInTestDirectory(File)`. The analyzed file is
`context.definingUnit.file`; `context.allUnits` covers parts. From a folder,
`getFile(relPath)` and `getChildren()` return analyzer `File`/`Folder` objects
(`package:analyzer/file_system/file_system.dart`) with `exists`,
`readAsStringSync()`, `parent` and `provider`.

The shape here is different from the single-config-file case that
`AnalysisOptionsConfig` handles, and that difference drives the design:

- There are many `subpack.yaml` files — 48 in this repo — nested at arbitrary
  depth under `lib/` and `test/`.
- A verdict on one import depends on more than the nearest `subpack.yaml`. It
  depends on the chain of enclosing subpacks up to the package root, and on the
  `subpack.yaml` governing the import *target*. Dependency entries like
  `/lib/src/utils` are resolved against the package root.

So the unit to load and cache is the whole subpack tree of a package, keyed by
`WorkspacePackage.root.path`, discovered by a recursive walk with
`Folder.getChildren()`. Walking upward from the analyzed file is only enough to
find its own subpack, not the targets it imports.

For the import target, `AnalysisSession.uriConverter.uriToPath(Uri)` resolves a
`package:` URI to a path; relative URIs resolve against the importing file's
folder. The resolved element model gives the same thing via the imported
library's source, but the declared URI is closer to what the subpack rules are
actually about, so prefer whichever matches the CLI's existing behaviour.

Rules hook directives through `registry.addImportDirective`,
`addExportDirective` and `addPartDirective`; `addCompilationUnit` and
`afterLibrary` are available if a whole-library view is needed.

## Re-analysis when a `subpack.yaml` changes

Nothing in the analyzer does this for us, and it cannot be delegated: the
analyzer's dependency tracking covers Dart files only. `AnalysisContext.changeFile`
documents that non-Dart files "will not re-create analysis contexts". The
watching and the invalidation both have to be ours.

This matters more here than it would for a single config file. Editing a
`subpack.yaml` is a normal part of restructuring code, and without invalidation
the editor would keep showing verdicts from a stale tree until the server
restarts.

**Watching.** `Resource.watch()` returns a `ResourceWatcher` with a
`Stream<WatchEvent> changes` and a `ready` future — public API on the analyzer
`File` and `Folder`. Watch the package root folder rather than each
`subpack.yaml` individually and filter events by basename. One subscription per
package then covers modification, and also addition and removal, which matters
because creating or deleting a `subpack.yaml` moves the subpack boundaries.
Get the provider from `context.definingUnit.file.provider` so the watcher sees
the same file system the rule reads.

**Invalidation.** `AnalysisContext.changeFile(path)` followed by
`await applyPendingFileChanges()`, both public, reachable from a rule as
`context.libraryElement?.session.analysisContext`. Pass the Dart files to
re-analyze; `contextRoot.analyzedFiles()` filtered to `.dart` and to paths inside
the package gives the set.

Scope the invalidation to the whole package. A changed `subpack.yaml` can flip
verdicts both for files inside that subpack and for any file elsewhere in the
package that imports into it, so narrowing to one directory would miss cases.

**Why that produces fresh diagnostics.** The plugin isolate runs its own
`AnalysisContextCollectionImpl` and subscribes to its scheduler
(`analysis_server_plugin`, `lib/src/plugin_server.dart`, in
`_createContextCollection`). `ResolvedUnitResult` and `ErrorsResult` events become
`analysis.errors` notifications. Re-resolving the units is enough; no extra
notification plumbing is needed.

**What is not available.** The plugin server handles
`analysis.handleWatchEvents` and forwards modified paths to `driver.changeFile`,
but `Plugin` and `PluginRegistry` expose no hook to observe those events, and a
non-Dart path handed to `driver.changeFile` is inert anyway. There is no way to
piggyback on the server's own watching.

**Shape.** Capture the `AnalysisContext` the first time a rule runs for a given
package root, and register the watcher then. On a change, evict the cached tree
for that package, invalidate its Dart files, then apply the pending changes.

Do this asynchronously, never from inside a visitor: `changeFile` invalidates the
current session and re-entrant use during analysis surfaces as
`InconsistentAnalysisException`. Watcher ownership belongs on the `Plugin`, which
has a `shutDown()` hook for cancelling subscriptions; rules have no lifecycle of
their own. Editors write in bursts, so debounce the change stream.

## Gotchas

**Parse-only rules and `libraryElement`.** A subpack rule only needs directives,
so it is a candidate for `canUseParsedResult => true`, which lets the plugin
server take a much cheaper path (see the `analysis_server_plugin` 0.3.23 changelog
entry). But `RuleContextWithParsedResults` throws `UnsupportedError` from
`libraryElement`, `typeProvider` and `typeSystem`. Anything reached through
`context.libraryElement` — including `AnalysisOptionsConfig.of` as written today,
and the `uriConverter` and `analysisContext` suggested above — would throw rather
than degrade. `context.package` and `context.definingUnit.file` work in both
kinds of context. Decide early whether the rule is parse-only, and if so find
another route to the session or guard the access.

**Cost per library.** `registerNodeProcessors` runs for every analyzed library,
so the cached tree lookup is on a hot path. Build once per package, look up by
path.

## Unverified

None of the runtime behaviour below was exercised; it is all read off the
analyzer and plugin sources.

- Whether `WorkspacePackage.root` is the member package directory rather than the
  workspace root under a pub workspace. The whole monorepo shares one
  `package_config.json`, so check this first — the design above depends on it.
- The watching and invalidation path end to end.
- Whether `changeFile` on a path the driver has not previously seen is a no-op or
  an error.
- Under one-shot `dart analyze` there is no long-running process, so watching is
  moot. Make sure the watcher setup is harmless there.

For any verification, use the SDK pinned in `.fvmrc` — Flutter 3.50.0 / Dart
3.14.0, at `~/.fvm/versions/3.50.0/bin/cache/dart-sdk/bin/dart`. `~/.fvm/default`
points at an older version whose Dart cannot satisfy this workspace's
constraints, and the plugin fails to bootstrap under it.

## Related constraint

Plugins can only be enabled and configured in the options file at the root of the
context. `AnalysisDriver.pluginsOptions` (`analyzer`,
`lib/src/dart/analysis/driver.dart`) reads `contextRoot.optionsFile` and nothing
else: "We currently only support plugins which are specified at the root of a
context". Rule configuration under a custom top-level key is different — that is
read by our own code, so it can live in whichever options file applies to the
analyzed file, which is what `AnalysisOptionsConfig` does. The analyzer ignores
unknown top-level keys without reporting a diagnostic.
