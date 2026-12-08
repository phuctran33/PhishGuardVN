import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:phishguard_features/phishguard_features.dart';

typedef CatalogBrand = ({String name, List<String> domains});
typedef CatalogSignal = ({
  String id,
  CatalogBrand brand,
  String kind,
  String zone
});
typedef _Alias = ({String id, bool specific});

/// Android's direct evidence uses the presentation snapshot built from the API catalog.
class OfflineBrandCatalog {
  OfflineBrandCatalog._({
    required this.version,
    required this.sha256,
    required this.brands,
    required Map<String, List<String>> owners,
    required Map<String, List<_Alias>> aliases,
    required Set<String> terms,
    required List<String> compounds,
    required PublicSuffixList privateSuffixes,
  })  : _owners = owners,
        _aliases = aliases,
        _terms = terms,
        _compounds = compounds,
        _privateSuffixes = privateSuffixes;

  final String version, sha256;
  final Map<String, CatalogBrand> brands;
  final Map<String, List<String>> _owners;
  final Map<String, List<_Alias>> _aliases;
  final Set<String> _terms;
  final List<String> _compounds;
  final PublicSuffixList _privateSuffixes;

  static Future<OfflineBrandCatalog> load([AssetBundle? bundle]) async {
    final source = await (bundle ?? rootBundle)
        .loadString('assets/brand_catalog_offline.json');
    final json = jsonDecode(source) as Map<String, dynamic>;
    final brandRows = json['brands'] as Map<String, dynamic>;
    final ownerRows = json['owners'] as Map<String, dynamic>;
    final aliasRows = json['aliases'] as Map<String, dynamic>;
    List<String> strings(dynamic list) =>
        (list as List<dynamic>).cast<String>();
    final brands = brandRows.map((key, value) => MapEntry(
          key,
          (name: value[0] as String, domains: strings(value[1])),
        ));
    final owners = ownerRows.map((key, value) => MapEntry(key, strings(value)));
    final aliases = aliasRows.map((key, value) => MapEntry(
          key,
          (value as List<dynamic>)
              .map((entry) =>
                  (id: entry[0] as String, specific: entry[1] as bool))
              .toList(),
        ));
    final ids = {
      ...owners.values.expand((ids) => ids),
      ...aliases.values.expand((rows) => rows.map((row) => row.id))
    };
    if (brands.isEmpty || !brands.keys.toSet().containsAll(ids)) {
      throw const FormatException('Danh mục thương hiệu offline không hợp lệ.');
    }
    return OfflineBrandCatalog._(
      version: json['version'] as String,
      sha256: json['sha256'] as String,
      brands: brands,
      owners: owners,
      aliases: aliases,
      terms: strings(json['terms']).toSet(),
      compounds: strings(json['compounds']),
      privateSuffixes:
          PublicSuffixList.fromRules(strings(json['private_suffixes'])),
    );
  }

  List<CatalogSignal> inspect(ParsedUrl parsed) {
    if (!parsed.isValid) return const [];
    final signals = <CatalogSignal>{};
    void add(String id, String kind, String zone) {
      if (signals.length < 24) {
        signals.add((id: id, brand: brands[id]!, kind: kind, zone: zone));
      }
    }

    final labels = parsed.hostname.split('.');
    final registered = parsed.registrableDomain;
    final privateSuffix = _privateSuffixes.suffixIndex(labels);
    final isTenant = privateSuffix < labels.length;
    final boundary = isTenant
        ? privateSuffix - 1
        : (registered == null
            ? -1
            : labels.length - registered.split('.').length);
    final site = boundary < 0 ? '' : labels.skip(boundary).join('.');
    // Use definite catalog ownership only for a conventional ASCII hostname.
    final input = parsed.rawUrl;
    final explicit = RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false)
        .firstMatch(input);
    final start = explicit?.end ?? (input.startsWith('//') ? 2 : 0);
    final authority = input.substring(start).split(RegExp(r'[/#?]')).first;
    final owners = RegExp(r'^[\x00-\x7f]+$').hasMatch(authority)
        ? _owners[site] ?? const <String>[]
        : const <String>[];
    for (final id in owners) {
      add(id, 'Miền khớp danh mục', 'Domain');
    }
    for (var i = 0; i <= boundary && i < 32; i++) {
      final zone = i < boundary
          ? 'Subdomain'
          : isTenant
              ? 'Tenant'
              : 'Domain';
      final label = decodeHost(labels[i]);
      for (final (alias, ambiguous) in _matches(label)) {
        if (!owners.contains(alias.id)) {
          add(
              alias.id,
              ambiguous
                  ? 'Tên có nhiều cách hiểu'
                  : 'Tên thương hiệu ở miền khác',
              zone);
        }
      }
    }

    for (final segment in parsed.path.split('/').take(33)) {
      for (final (alias, ambiguous)
          in _matches(_decode(segment), content: true)) {
        add(
            alias.id,
            ambiguous ? 'Tên có nhiều cách hiểu' : 'Tên trong nội dung URL',
            'Path');
      }
    }
    for (final field in parsed.query.split('&').take(32)) {
      if (!field.contains('=')) continue;
      final index = field.indexOf('=');
      for (final part in [
        field.substring(0, index),
        field.substring(index + 1)
      ]) {
        for (final (alias, ambiguous)
            in _matches(_decode(part.replaceAll('+', ' ')), content: true)) {
          add(
              alias.id,
              ambiguous ? 'Tên có nhiều cách hiểu' : 'Tên trong nội dung URL',
              'Query');
        }
      }
    }
    return signals.toList(growable: false);
  }

  Iterable<(_Alias, bool)> _matches(String text, {bool content = false}) sync* {
    final bounded = String.fromCharCodes(text.runes.take(384));
    final words = RegExp(r'[a-z0-9]+')
        .allMatches(foldText(bounded))
        .map((m) => m[0]!)
        .take(24)
        .toList();
    final cue = words.any(_terms.contains);
    var direct = false;
    for (var start = 0; start < words.length; start++) {
      final last = (start + 5).clamp(0, words.length);
      for (var end = last; end > start; end--) {
        final key = words.sublist(start, end).join();
        if (key.length <= 4 && words.length > end - start && !cue) continue;
        final aliases = _aliases[key] ?? const <_Alias>[];
        for (final alias in aliases) {
          if (!alias.specific && content && !cue) continue;
          direct = true;
          yield (alias, !alias.specific || aliases.length > 1);
        }
      }
    }
    if (direct || content || words.length != 1) return;
    final token = words.single;
    for (final term in _compounds) {
      final base = token.startsWith(term)
          ? token.substring(term.length)
          : token.endsWith(term)
              ? token.substring(0, token.length - term.length)
              : token;
      if (base == token || base.length < 4) continue;
      final aliases = _aliases[base];
      if (aliases != null && aliases.length == 1 && aliases.single.specific) {
        yield (aliases.single, false);
      }
    }
  }
}

String _decode(String input) {
  final bounded = String.fromCharCodes(input.runes.take(512));
  try {
    return Uri.decodeComponent(bounded);
  } on FormatException {
    return bounded;
  } on ArgumentError {
    return bounded;
  }
}
