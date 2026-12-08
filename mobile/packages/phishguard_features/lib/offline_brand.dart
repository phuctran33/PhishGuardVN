import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'risk_policy.dart';
import 'src/brand.dart' show osaDistance, tokensOf;
import 'src/idna.dart' show decodeHost;
import 'src/psl.dart';
import 'src/url_parser.dart';

typedef CatalogBrand = ({String name, List<String> domains});
typedef CatalogSignal = ({
  String id,
  CatalogBrand brand,
  String kind,
  String zone,
});
typedef _Alias = ({String id, bool specific});
typedef CatalogInspection = ({
  List<CatalogSignal> signals,
  InspectionSignal scope,
  bool findingsTruncated,
});

const _maxCandidates = 40;
const _maxHostLabels = 32;
const _maxContentFields = 32;
const _maxEncodedLength = 512;
const _maxComponentLength = 384;
const _maxTokens = 24;
const _maxFindings = 24;
const _compoundSteps = 4;

final _digit = RegExp('[0-9]');
final _authorityEnd = RegExp(r'[/#?:]');

bool _ascii(String value) => value.codeUnits.every((char) => char < 128);
int _editBudget(int length) => length >= 10 ? 2 : (length >= 5 ? 1 : 0);

/// Presentation catalog. The frozen E2 feature reference is a separate asset.
class OfflineBrandCatalog {
  OfflineBrandCatalog._({
    required this.version,
    required this.engineVersion,
    required this.sha256,
    required this.brands,
    required Map<String, List<String>> owners,
    required Map<String, List<_Alias>> aliases,
    required Set<String> terms,
    required List<String> compounds,
    required Set<String> credentials,
    required Map<String, List<String>> deletions,
    required Map<String, List<String>> skeletons,
    required Map<int, String> confusables,
    required PublicSuffixList privateSuffixes,
  })  : _owners = owners,
        _aliases = aliases,
        _terms = terms,
        _compounds = compounds,
        _credentials = credentials,
        _deletions = deletions,
        _skeletons = skeletons,
        _confusables = confusables,
        _privateSuffixes = privateSuffixes;

  final String version, engineVersion, sha256;
  final Map<String, CatalogBrand> brands;
  final Map<String, List<String>> _owners, _deletions, _skeletons;
  final Map<String, List<_Alias>> _aliases;
  final Set<String> _terms, _credentials;
  final List<String> _compounds;
  final Map<int, String> _confusables;
  final PublicSuffixList _privateSuffixes;

  factory OfflineBrandCatalog.fromJson(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    Map<String, dynamic> table(String key) => json[key] as Map<String, dynamic>;
    List<String> strings(dynamic row) => List<String>.unmodifiable(row as List);
    Map<String, List<String>> lists(String key) =>
        table(key).map((key, row) => MapEntry(key, strings(row)));

    final brands = table('brands').map(
      (key, value) =>
          MapEntry(key, (name: value[0] as String, domains: strings(value[1]))),
    );
    final owners = lists('owners');
    final aliases = table('aliases').map(
      (key, value) => MapEntry(
        key,
        (value as List)
            .map((row) => (id: row[0] as String, specific: row[1] as bool))
            .toList(growable: false),
      ),
    );
    final ids = {
      ...owners.values.expand((ids) => ids),
      ...aliases.values.expand((rows) => rows.map((row) => row.id)),
    };
    final deletions = lists('near_deletions');
    final skeletons = lists('skeletons');
    if (brands.isEmpty ||
        !brands.keys.toSet().containsAll(ids) ||
        !aliases.keys.toSet().containsAll([
          ...deletions.values.expand((rows) => rows),
          ...skeletons.values.expand((rows) => rows),
        ])) {
      throw const FormatException('Danh mục thương hiệu offline không hợp lệ.');
    }
    return OfflineBrandCatalog._(
      version: json['version'] as String,
      engineVersion: json['inspection_engine_version'] as String,
      sha256: json['sha256'] as String,
      brands: brands,
      owners: owners,
      aliases: aliases,
      terms: strings(json['terms']).toSet(),
      compounds: strings(json['compounds']),
      credentials: strings(json['credential_terms']).toSet(),
      deletions: deletions,
      skeletons: skeletons,
      confusables: table('confusables')
          .map((key, row) => MapEntry(int.parse(key), row as String)),
      privateSuffixes: PublicSuffixList.fromRules(
        strings(json['private_suffixes']),
      ),
    );
  }

  CatalogInspection inspect(ParsedUrl parsed) {
    if (!parsed.isValid) throw ArgumentError('Invalid URL for inspection');
    final signals = <CatalogSignal>{};
    final credentialBrands = <String>{};
    final limits = <String>{};
    var truncated = false;
    void add(String id, String kind, String zone) {
      final signal = (id: id, brand: brands[id]!, kind: kind, zone: zone);
      if (signals.length == _maxFindings) {
        truncated |= !signals.contains(signal);
      } else {
        signals.add(signal);
      }
    }

    final labels = parsed.hostname.split('.');
    final registered = parsed.registrableDomain;
    final suffix = _privateSuffixes.suffixIndex(labels);
    final isTenant = !parsed.isIp && suffix < labels.length;
    final boundary = parsed.isIp
        ? -1
        : isTenant
            ? suffix - 1
            : registered == null
                ? -1
                : labels.length - registered.split('.').length;
    if (boundary < 0 && !parsed.isIp && !isTenant) {
      limits.add('unknown_site_boundary');
    }
    if (boundary >= _maxHostLabels) limits.add('hostname_labels');
    final site = boundary < 0 ? '' : labels.skip(boundary).join('.');
    final input = parsed.rawUrl;
    final rawStart = schemeStripRe.firstMatch(input)?.end ?? 0;
    final rawLabels =
        input.substring(rawStart).split(_authorityEnd).first.split('.');
    final mapped = [
      for (var index = 0; index <= boundary; index++)
        _mappedGlyph(rawLabels, index, decodeHost(labels[index])),
    ];
    final owners =
        mapped.contains(true) ? const <String>[] : _owners[site] ?? const [];
    for (final id in owners) {
      add(id, 'Miền khớp danh mục', 'Domain');
    }

    for (var index = 0; index <= boundary && index < _maxHostLabels; index++) {
      final zone =
          index < boundary ? 'Subdomain' : (isTenant ? 'Tenant' : 'Domain');
      final label = decodeHost(labels[index]);
      final tokens = _scanTokens(label, limits);
      final credential = tokens.any(_credentials.contains);
      final actionable = index == boundary;
      final direct = <String>{};
      void specific(_Alias alias, String kind, bool sensitive) {
        direct.add(alias.id);
        if (owners.contains(alias.id)) return;
        if (actionable && sensitive) credentialBrands.add(alias.id);
        add(alias.id, kind, zone);
      }

      for (final (alias, ambiguous) in _matches(tokens, content: false)) {
        if (ambiguous) {
          if (!owners.contains(alias.id)) {
            add(alias.id, 'Tên có nhiều cách hiểu', zone);
          }
        } else {
          specific(
            alias,
            mapped[index]
                ? 'Tên nhìn gần giống'
                : 'Tên thương hiệu ở miền khác',
            credential,
          );
        }
      }

      final candidates = {
        for (final part in label.split('-').take(_maxTokens))
          if (part.isNotEmpty && !_terms.contains(part)) part: credential,
      };
      for (final part in candidates.keys.toList()) {
        for (final entry in _compoundParts(part).entries) {
          final base = tokensOf(entry.key);
          final members = _aliases[base.join()] ?? const <_Alias>[];
          final sensitive = credential || entry.value;
          if (base.length == 1 &&
              members.length == 1 &&
              members.single.specific) {
            specific(members.single, 'Tên thương hiệu ở miền khác', sensitive);
          } else if (sensitive) {
            candidates[entry.key] = true;
          }
        }
      }
      if (direct.isEmpty) {
        candidates.putIfAbsent(label.replaceAll('-', ''), () => credential);
      }
      for (final candidate in candidates.keys.toList()..sort()) {
        for (final (alias, skeleton) in _near(candidate, limits)) {
          if (owners.contains(alias.id) || direct.contains(alias.id)) continue;
          if (actionable && skeleton && candidates[candidate]!) {
            credentialBrands.add(alias.id);
          }
          add(alias.id, 'Tên nhìn gần giống', zone);
        }
      }
    }

    void content(String text, String zone, {bool query = false}) {
      if (text.runes.length > _maxEncodedLength) {
        limits.add('component_length');
        return;
      }
      final input = query ? text.replaceAll('+', ' ') : text;
      String decoded;
      try {
        decoded = Uri.decodeComponent(input);
      } on FormatException {
        limits.add('component_encoding');
        return;
      } on ArgumentError {
        limits.add('component_encoding');
        return;
      }
      for (final (alias, ambiguous) in _matches(
        _scanTokens(decoded, limits),
        content: true,
      )) {
        add(
          alias.id,
          ambiguous ? 'Tên có nhiều cách hiểu' : 'Tên trong nội dung URL',
          zone,
        );
      }
    }

    final segments =
        parsed.path.split('/').where((part) => part.isNotEmpty).toList();
    final fields =
        parsed.query.split('&').where((part) => part.isNotEmpty).toList();
    if (segments.length > _maxContentFields) limits.add('path_segments');
    if (fields.length > _maxContentFields) limits.add('query_fields');
    for (final segment in segments.take(_maxContentFields)) {
      content(segment, 'Path');
    }
    for (final field in fields.take(_maxContentFields)) {
      if (field.runes.length > _maxEncodedLength) {
        limits.add('component_length');
        continue;
      }
      final equals = field.indexOf('=');
      content(
        equals < 0 ? field : field.substring(0, equals),
        'Query',
        query: true,
      );
      if (equals >= 0) {
        content(field.substring(equals + 1), 'Query', query: true);
      }
    }

    return (
      signals: signals.toList(growable: false),
      scope: InspectionSignal(
        version: engineVersion,
        complete: limits.isEmpty,
        capabilities: const [
          'url_structure',
          'brand_direct',
          'brand_compound',
          'brand_typo',
          'brand_skeleton',
        ],
        credentialBrandIds:
            (credentialBrands.toList()..sort()).take(16).toList(),
        scopeLimits: limits.toList()..sort(),
      ),
      findingsTruncated: truncated,
    );
  }

  bool _mappedGlyph(List<String> raw, int index, String decoded) {
    if (index >= raw.length) return false;
    final canonical = unorm.nfc(raw[index].toLowerCase());
    return !_ascii(canonical) && canonical != decoded;
  }

  List<String> _scanTokens(String value, Set<String> limits) {
    if (value.runes.length > _maxComponentLength) {
      limits.add('component_length');
      return const [];
    }
    final tokens = tokensOf(value);
    if (tokens.length > _maxTokens) limits.add('component_tokens');
    return tokens.take(_maxTokens).toList();
  }

  Iterable<(_Alias, bool)> _matches(
    List<String> words, {
    required bool content,
  }) sync* {
    final cue = words.any(_terms.contains);
    for (var start = 0; start < words.length; start++) {
      final last = (start + 5).clamp(0, words.length);
      for (var end = last; end > start; end--) {
        final key = words.sublist(start, end).join();
        if (key.length <= 4 && words.length > end - start && !cue) continue;
        final aliases = _aliases[key] ?? const <_Alias>[];
        for (final alias in aliases) {
          if (!alias.specific && content && !cue) continue;
          yield (alias, !alias.specific || aliases.length > 1);
        }
      }
    }
  }

  Map<String, bool> _compoundParts(String token) {
    var frontier = {token: false};
    final result = <String, bool>{};
    for (var step = 0; step < _compoundSteps; step++) {
      final next = <String, bool>{};
      for (final entry in frontier.entries) {
        final value = entry.key;
        for (final cue in _compounds) {
          if (value.length - cue.length < 4) continue;
          final sensitive = entry.value || _credentials.contains(cue);
          if (value.startsWith(cue)) {
            final base = value.substring(cue.length);
            next[base] = (next[base] ?? false) || sensitive;
          }
          if (value.endsWith(cue)) {
            final base = value.substring(0, value.length - cue.length);
            next[base] = (next[base] ?? false) || sensitive;
          }
        }
      }
      if (next.isEmpty) break;
      for (final entry in next.entries) {
        result[entry.key] = (result[entry.key] ?? false) || entry.value;
      }
      frontier = next;
    }
    return result;
  }

  Iterable<(_Alias, bool)> _near(String value, Set<String> limits) sync* {
    final ascii = _ascii(value);
    final key = tokensOf(value).join();
    if (!ascii || _digit.hasMatch(value)) {
      final skeleton = unorm.nfd(
        unorm
            .nfd(value.toLowerCase())
            .runes
            .map((code) => _confusables[code] ?? String.fromCharCode(code))
            .join(),
      );
      for (final alias in _skeletons[skeleton] ?? const <String>[]) {
        if (alias != key) yield (_aliases[alias]!.single, true);
      }
    }
    if (!ascii ||
        key.length < 4 ||
        key.length > 25 ||
        _aliases.containsKey(key)) {
      return;
    }
    final words = {key};
    for (var i = 0; i < _editBudget(key.length + 1); i++) {
      for (final word in words.toList()) {
        for (var index = 0; index < word.length; index++) {
          words.add(word.substring(0, index) + word.substring(index + 1));
        }
      }
    }
    final matches =
        <String>{for (final word in words) ...?_deletions[word]}.toList()
          ..sort((left, right) {
            final delta = (left.length - key.length).abs().compareTo(
                  (right.length - key.length).abs(),
                );
            return delta == 0 ? left.compareTo(right) : delta;
          });
    if (matches.length > _maxCandidates) limits.add('near_candidates');
    for (final match in matches.take(_maxCandidates)) {
      final budget = _editBudget(match.length);
      if ((match.length - key.length).abs() > budget) continue;
      final distance = osaDistance(key, match);
      if (distance > 0 && distance <= budget) {
        yield (_aliases[match]!.single, false);
      }
    }
  }
}
