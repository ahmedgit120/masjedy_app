import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Deletes the temporary files `share_plus` materialises for a share.
///
/// How share_plus actually stores an in-memory file (verified against
/// share_plus 11.1.0 / share_plus_platform_interface 6.1.0):
/// - The Dart side writes the bytes to
///   `<temporaryDirectory>/<UUID v4>/<fileName>` and never deletes it.
/// - On Android the native side then copies that file into
///   `<cacheDir>/share_plus/<fileName>` for the FileProvider grant;
///   it only clears that folder at the START of the next share.
///
/// Those copies contain the user's prayer times (and, if they chose
/// to show it, their place name), so they are user data: delete-my-data
/// must remove them, and leftovers from a previous share are cleaned
/// at app startup and before the next share — never immediately after
/// returning from the share sheet, because the receiving app may not
/// have read the file yet.
///
/// Deletion is deliberately narrow ("بحذر"): only files whose name is
/// one of ours (`masjedy-*.png` / `masjedy-*.pdf`) inside a UUID-named
/// folder in the temp root, or directly inside `cache/share_plus`, are
/// removed. Anything else — other files in the same UUID folder, other
/// folders, symlinks — is left untouched. A UUID folder is removed
/// only once it is empty.
class ShareTempCleanup {
  ShareTempCleanup._();

  static final RegExp _uuidFolder = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static final RegExp _ourFile = RegExp(r'^masjedy-[a-z0-9-]+\.(png|pdf)$');

  static bool isUuidFolderName(String name) => _uuidFolder.hasMatch(name);
  static bool isShareFileName(String name) => _ourFile.hasMatch(name);

  static String _baseName(String path) =>
      path.split(Platform.pathSeparator).last;

  /// Resolves the real platform roots and cleans them. Best-effort:
  /// a missing plugin/root never throws into startup or sharing.
  static Future<void> cleanPlatformShareTemp() async {
    Directory? tempRoot;
    Directory? cacheRoot;
    try {
      tempRoot = await getTemporaryDirectory();
    } catch (_) {}
    try {
      cacheRoot = await getApplicationCacheDirectory();
    } catch (_) {}
    if (tempRoot == null && cacheRoot == null) return;
    await clean(tempRoot: tempRoot, cacheRoot: cacheRoot);
  }

  /// Cleans [tempRoot] (UUID folders + the legacy app-owned
  /// `masjedy_share` folder + stray own files) and
  /// `[cacheRoot]/share_plus`. Returns how many of our files were
  /// deleted. Injectable roots keep this unit-testable with real
  /// temporary directories.
  static Future<int> clean({Directory? tempRoot, Directory? cacheRoot}) async {
    var deleted = 0;
    if (tempRoot != null) deleted += await _cleanTempRoot(tempRoot);
    if (cacheRoot != null) {
      deleted += await _cleanSharePlusCache(
        Directory('${cacheRoot.path}${Platform.pathSeparator}share_plus'),
      );
    }
    return deleted;
  }

  static Future<int> _cleanTempRoot(Directory root) async {
    var deleted = 0;
    List<FileSystemEntity> entries;
    try {
      if (!await root.exists()) return 0;
      entries = await root.list(followLinks: false).toList();
    } catch (_) {
      return 0;
    }
    for (final entry in entries) {
      try {
        final name = _baseName(entry.path);
        final type = await FileSystemEntity.type(
          entry.path,
          followLinks: false,
        );
        if (type == FileSystemEntityType.file && isShareFileName(name)) {
          await File(entry.path).delete();
          deleted++;
        } else if (type == FileSystemEntityType.directory &&
            name == 'masjedy_share') {
          // Legacy app-owned folder (pre-share_plus cleanup target).
          deleted += await _deleteOurFilesIn(Directory(entry.path));
          await _deleteIfEmpty(Directory(entry.path));
        } else if (type == FileSystemEntityType.directory &&
            isUuidFolderName(name)) {
          deleted += await _deleteOurFilesIn(Directory(entry.path));
          await _deleteIfEmpty(Directory(entry.path));
        }
        // Everything else (non-UUID folders, other files, links)
        // is not ours to touch.
      } catch (_) {
        // One undeletable entry must not stop the rest.
      }
    }
    return deleted;
  }

  static Future<int> _cleanSharePlusCache(Directory sharePlusDir) async {
    var deleted = 0;
    try {
      if (!await sharePlusDir.exists()) return 0;
      deleted += await _deleteOurFilesIn(sharePlusDir);
      await _deleteIfEmpty(sharePlusDir);
    } catch (_) {}
    return deleted;
  }

  /// Deletes only our `masjedy-*.png|pdf` regular files directly
  /// inside [dir]; nested folders and other names stay.
  static Future<int> _deleteOurFilesIn(Directory dir) async {
    var deleted = 0;
    List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } catch (_) {
      return 0;
    }
    for (final entry in entries) {
      try {
        if (!isShareFileName(_baseName(entry.path))) continue;
        final type = await FileSystemEntity.type(
          entry.path,
          followLinks: false,
        );
        if (type != FileSystemEntityType.file) continue;
        await File(entry.path).delete();
        deleted++;
      } catch (_) {}
    }
    return deleted;
  }

  static Future<void> _deleteIfEmpty(Directory dir) async {
    try {
      if (await dir.exists() && await dir.list().isEmpty) {
        await dir.delete();
      }
    } catch (_) {}
  }
}
