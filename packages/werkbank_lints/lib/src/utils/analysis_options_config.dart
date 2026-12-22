import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/dart/analysis/session.dart';
import 'package:analyzer/dart/analysis/uri_converter.dart';
import 'package:analyzer/file_system/file_system.dart';
// The analysis options file that applies to a specific analyzed file is only
// exposed on the implementation of `AnalysisOptions`.
// ignore: implementation_imports
import 'package:analyzer/src/analysis_options/analysis_options.dart';
// `Merger` implements the merge semantics that the analyzer itself uses for
// included analysis options files.
// ignore: implementation_imports
import 'package:analyzer/src/util/yaml.dart';
import 'package:yaml/yaml.dart';

/// The configuration of an analysis rule, read from the `analysis_options.yaml`
/// file that applies to the analyzed files.
///
/// The contents of all files reachable through `include` directives are merged
/// into the contents of the applying file. Values of an including file take
/// precedence over the values of the files it includes, while maps and lists
/// are merged where possible.
///
/// A single rule instance is used for all analyzed files, which may be subject
/// to different analysis options files. Therefore the configuration is cached
/// per analysis options file.
class AnalysisOptionsConfig<T> {
  AnalysisOptionsConfig({required this.parse});

  /// Creates the configuration from the merged contents of the analysis
  /// options file.
  ///
  /// The passed map is `null` if no analysis options file applies to the
  /// analyzed files or if its contents could not be read.
  final T Function(YamlMap? options) parse;

  final Map<String?, T> _configByOptionsPath = {};

  /// The configuration that applies to the files analyzed in [context].
  T of(RuleContext context) {
    final session = context.libraryElement?.session;
    final optionsFile = session == null
        ? null
        : _optionsFileFor(session, context.definingUnit.file);
    final path = optionsFile?.path;
    if (_configByOptionsPath.containsKey(path)) {
      return _configByOptionsPath[path] as T;
    }
    final options = session == null || optionsFile == null
        ? null
        : _mergedOptions(optionsFile, session.uriConverter, {});
    return _configByOptionsPath[path] = parse(options);
  }
}

/// The analysis options file that applies to [file], which is not necessarily
/// the one of the context root.
File? _optionsFileFor(AnalysisSession session, File file) {
  final options = session.analysisContext.getAnalysisOptionsForFile(file);
  return options is AnalysisOptionsImpl ? options.file : null;
}

/// The contents of [file] with the contents of all files it includes merged in.
///
/// [visitedPaths] guards against cyclic includes.
YamlMap? _mergedOptions(
  File file,
  UriConverter uriConverter,
  Set<String> visitedPaths,
) {
  if (!visitedPaths.add(file.path)) {
    return null;
  }
  final YamlNode yaml;
  try {
    yaml = loadYamlNode(file.readAsStringSync());
  } on FileSystemException {
    return null;
  } on YamlException {
    return null;
  }
  if (yaml is! YamlMap) {
    return null;
  }
  YamlMap? included;
  for (final includedFile in _includedFiles(file, yaml, uriConverter)) {
    final includedOptions = _mergedOptions(
      includedFile,
      uriConverter,
      visitedPaths,
    );
    if (includedOptions == null) {
      continue;
    }
    included = included == null
        ? includedOptions
        : Merger().mergeMap(included, includedOptions);
  }
  return included == null ? yaml : Merger().mergeMap(included, yaml);
}

Iterable<File> _includedFiles(
  File file,
  YamlMap options,
  UriConverter uriConverter,
) sync* {
  final includeNode = options['include'];
  final uris = switch (includeNode) {
    String() => [includeNode],
    YamlList() => [
      for (final uri in includeNode)
        if (uri is String) uri,
    ],
    _ => const <String>[],
  };
  for (final uri in uris) {
    final includedFile = _resolveInclude(file, uri, uriConverter);
    if (includedFile != null) {
      yield includedFile;
    }
  }
}

File? _resolveInclude(File file, String uri, UriConverter uriConverter) {
  final parsedUri = Uri.tryParse(uri);
  if (parsedUri == null) {
    return null;
  }
  if (!parsedUri.hasScheme) {
    return file.provider.getFile(file.parent.canonicalizePath(uri));
  }
  final path = uriConverter.uriToPath(parsedUri);
  return path == null ? null : file.provider.getFile(path);
}
