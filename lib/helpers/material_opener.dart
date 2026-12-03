import 'package:flutter/material.dart';

import '../config/eco_config.dart';
import '../services/material_cache_service.dart';
import '../services/performance_logger.dart';
import 'material_handler.dart';

/// Opens a learning material according to two independent
/// techniques, whatever the data source of the card (SQLite or
/// Firestore):
///
/// | optimisedMedia | offlineCache | What happens                         |
/// |----------------|--------------|--------------------------------------|
/// | off            | off          | original file streamed every time    |
/// | on             | off          | optimised file streamed every time   |
/// | off            | on           | original file downloaded once        |
/// | on             | on           | optimised file downloaded once (Eco) |
class MaterialOpener {

  static final MaterialCacheService _cache = MaterialCacheService();

  /// The file used for this material.
  ///
  /// optimisedMedia uses the optimised file only when the Cloud
  /// Function made one. It only optimises images and videos, so
  /// PDFs and audio always use the original file (before, they
  /// could not be opened when optimisedMedia was on).
  static MaterialVariant variantFor(Map<String, dynamic> material) {
    final hasOptimised =
        (material['eco_file_path'] ?? '').toString().isNotEmpty;
    return EcoConfig.current.has(EcoTechnique.optimisedMedia) && hasOptimised
        ? MaterialVariant.optimised
        : MaterialVariant.original;
  }

  /// Local path if the material can be opened from the phone with
  /// the current configuration, otherwise null (for the
  /// "available offline" icon).
  static Future<String?> cachedPath(Map<String, dynamic> material) async {
    if (!EcoConfig.current.has(EcoTechnique.offlineCache)) return null;
    return _cache.getCachedPath(material, variantFor(material));
  }

  /// [onBusy] is called with true while a file is being downloaded
  /// (so a card can show a spinner) and false when done.
  static Future<void> open(
      BuildContext context,
      Map<String, dynamic> material, {
        void Function(bool busy)? onBusy,
      }) async {
    final fileType = (material['type'] ?? '').toString().toLowerCase();
    final title = (material['title'] ?? '').toString();
    final label = EcoConfig.current.label;
    final variant = variantFor(material);
    final useCache = EcoConfig.current.has(EcoTechnique.offlineCache);

    try {
      String path;

      if (useCache) {
        final cached = await _cache.getCachedPath(material, variant);

        if (cached != null) {
          path = cached;
        } else {
          onBusy?.call(true);
          final session = await PerformanceLogger.start();

          final result = await _cache.getOrDownload(material, variant);
          path = result.path;

          if (result.downloaded) {
            await PerformanceLogger.finish(
              session,
              operation: 'Download Material ($fileType)',
              dataSource: 'Firebase Storage (${variant.name})',
              recordCount: 1,
            );
          }
          onBusy?.call(false);
        }
      } else if (variant == MaterialVariant.optimised) {
        // Streamed, but the smaller file. Needs one small request
        // for the download URL.
        path = await _cache.storageRef(material, variant).getDownloadURL();
      } else {
        // Original file streamed (Normal Mode)
        path = (material['file_url'] ?? '').toString();
      }

      if (!context.mounted) return;

      MaterialHandler.openMaterial(context, fileType, path, title, label);
    } catch (e) {
      debugPrint('Material error: $e');
      onBusy?.call(false);

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            useCache
                ? 'This material is not downloaded yet. '
                    'Connect to the internet once to save it for offline use.'
                : 'This material could not be opened. '
                    'Check your internet connection.',
          ),
        ),
      );
    }
  }
}
