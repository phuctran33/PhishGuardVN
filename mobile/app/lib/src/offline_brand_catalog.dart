import 'package:flutter/services.dart';
import 'package:phishguard_features/offline_brand.dart';

export 'package:phishguard_features/offline_brand.dart';

Future<OfflineBrandCatalog> loadOfflineBrandCatalog([
  AssetBundle? bundle,
]) async {
  final source = await (bundle ?? rootBundle).loadString(
    'assets/brand_catalog_offline.json',
  );
  return OfflineBrandCatalog.fromJson(source);
}
