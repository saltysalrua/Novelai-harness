import 'dart:io';

/// Attempts to create a filesystem symlink from [linkPath] to [targetPath].
///
/// Returns the created [Link] on success, or `null` when running on Windows
/// without Developer Mode / administrator privileges (errno 1314 / 5) so tests
/// can skip only symlink-specific sub-assertions locally while keeping full
/// coverage on Linux/macOS CI and privileged Windows environments.
Future<Link?> tryCreateTestSymlink(String linkPath, String targetPath) async {
  final link = Link(linkPath);
  try {
    await link.create(targetPath);
    return link;
  } on FileSystemException catch (e) {
    final code = e.osError?.errorCode;
    if (Platform.isWindows && (code == 1314 || code == 5)) {
      return null;
    }
    rethrow;
  }
}
