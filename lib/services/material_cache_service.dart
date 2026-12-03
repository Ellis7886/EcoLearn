import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'material_service.dart';

/// Which file of a material is used.
enum MaterialVariant {
  /// The file the lecturer uploaded (file_url).
  original,

  /// The smaller file made by the Cloud Function (eco_file_path).
  optimised,
}

/// Offline cache for learning materials (offlineCache technique).
///
/// A file is downloaded ONCE from Firebase Storage, stored in the
/// app's private folder and then opened from the phone with no
/// network traffic, also when the phone is offline (learning
/// continuity).
///
/// The original and the optimised file are cached separately, so
/// the offlineCache technique can be tested with or without the
/// optimisedMedia technique. The file name is fixed
/// (`<id>_<variant>_<name>`), so the cache also works for materials
/// that come from Firestore instead of SQLite.
class MaterialCacheService {

  final MaterialService _materialService = MaterialService();

  /// Firebase Storage reference of the chosen file.
  /// Throws if the optimised file does not exist yet.
  Reference storageRef(
      Map<String, dynamic> material,
      MaterialVariant variant,
      ) {
    if (variant == MaterialVariant.optimised) {
      final ecoPath = (material['eco_file_path'] ?? '').toString();
      if (ecoPath.isEmpty) {
        throw Exception('Optimised file is not available yet.');
      }
      return FirebaseStorage.instance.ref(ecoPath);
    }

    final url = (material['file_url'] ?? '').toString();
    if (url.isEmpty) {
      throw Exception('Material has no file URL.');
    }
    // Parses the URL only; no network request.
    return FirebaseStorage.instance.refFromURL(url);
  }

  Future<File> _targetFile(
      Map<String, dynamic> material,
      MaterialVariant variant,
      ) async {
    final dir = await getApplicationSupportDirectory();
    final folder = Directory('${dir.path}/eco_materials');
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }

    // Keep the original extension so the viewers know the type
    final fileName = storageRef(material, variant).name;
    return File('${folder.path}/${material['id']}_${variant.name}_$fileName');
  }

  /// Returns the local file path if this variant is already stored
  /// on the phone, otherwise null.
  Future<String?> getCachedPath(
      Map<String, dynamic> material,
      MaterialVariant variant,
      ) async {
    try {
      final file = await _targetFile(material, variant);
      if (await file.exists() && await file.length() > 0) {
        return file.path;
      }
    } catch (_) {
      // e.g. optimised file not available yet
    }
    return null;
  }

  /// Returns the local path, downloading the file first if needed.
  ///
  /// [downloaded] is set to true when a download happened
  /// (useful for the performance log).
  Future<({String path, bool downloaded})> getOrDownload(
      Map<String, dynamic> material,
      MaterialVariant variant,
      ) async {
    final cached = await getCachedPath(material, variant);
    if (cached != null) {
      return (path: cached, downloaded: false);
    }

    final target = await _targetFile(material, variant);
    final partial = File('${target.path}.part');

    // Download to a temporary file first so a broken download
    // is never treated as a complete file.
    await storageRef(material, variant).writeToFile(partial);
    await partial.rename(target.path);

    // Remember the path in SQLite (no-op if the material is not
    // stored in SQLite, e.g. when localData is off). The material
    // sync uses it to delete outdated files.
    await _materialService.updateLocalMaterial(
      material['id'].toString(),
      target.path,
      variant.name,
    );

    return (path: target.path, downloaded: true);
  }
}
