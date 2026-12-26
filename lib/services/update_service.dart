import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'storage_service.dart';

/// A release on GitHub that is newer than this app.
class AppUpdate {
  final String version;
  final String notes;
  final Uri url;
  final int size;

  /// Null if GitHub has no checksum for the file.
  final String? sha256;

  const AppUpdate({
    required this.version,
    required this.notes,
    required this.url,
    required this.size,
    this.sha256,
  });

  /// Reads GitHub's "latest release" answer. Null if it has no APK.
  static AppUpdate? fromRelease(Map<String, dynamic> release) {
    for (final asset in (release['assets'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      if (!'${asset['name']}'.toLowerCase().endsWith('.apk')) continue;
      final digest = '${asset['digest'] ?? ''}';
      return AppUpdate(
        version: '${release['tag_name']}'.replaceFirst(RegExp('^[vV]'), ''),
        notes: '${release['body'] ?? ''}',
        url: Uri.parse('${asset['browser_download_url']}'),
        size: asset['size'] as int,
        sha256: digest.startsWith('sha256:') ? digest.substring(7) : null,
      );
    }
    return null;
  }
}

/// Finds new versions on GitHub, downloads them and hands them to Android's installer.
class UpdateService {
  static const _channel = MethodChannel('streamkier/app');
  static final _latestRelease =
      Uri.parse('https://api.github.com/repos/mhartkhiss/streamkier/releases/latest');
  static const _checkEvery = Duration(hours: 6);

  final StorageService _storage;
  final http.Client _client;
  DateTime? _lastCheck;

  UpdateService(this._storage, {http.Client? client}) : _client = client ?? http.Client();

  /// Only Android can install an APK.
  static bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// The version of the running app, for example 1.1.0.
  Future<String?> currentVersion() async {
    try {
      return (await _channel.invokeMethod<String>('version'))?.split('+').first;
    } on MissingPluginException {
      return null;
    }
  }

  /// Whether [version] is newer than [current], comparing 1.10.0 above 1.9.0.
  static bool isNewer(String version, String current) {
    List<int> parts(String v) =>
        [for (final part in v.split(RegExp('[-+]')).first.split('.')) int.tryParse(part) ?? 0];
    final a = parts(version), b = parts(current);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final difference = (i < a.length ? a[i] : 0) - (i < b.length ? b[i] : 0);
      if (difference != 0) return difference > 0;
    }
    return false;
  }

  /// The newest release if it is newer than this app. Throws if GitHub can't be reached.
  Future<AppUpdate?> check() async {
    final current = await currentVersion();
    if (!isSupported || current == null) return null;
    final response = await _client.get(
      _latestRelease,
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 404) return null; // Nothing released yet.
    if (response.statusCode != 200) throw HttpException('GitHub: ${response.statusCode}');
    final update = AppUpdate.fromRelease(jsonDecode(utf8.decode(response.bodyBytes)));
    return update != null && isNewer(update.version, current) ? update : null;
  }

  /// The update to offer without being asked. Checks every few hours at most, and leaves out
  /// a version that was put off recently.
  Future<AppUpdate?> updateToOffer() async {
    final now = DateTime.now();
    if (_lastCheck != null && now.difference(_lastCheck!) < _checkEvery) return null;
    _lastCheck = now;
    try {
      final update = await check();
      if (update == null) {
        await _clearDownloads(); // Installed by now.
        return null;
      }
      return _storage.isUpdatePutOff(update.version) ? null : update;
    } catch (_) {
      return null; // Offline, or GitHub is busy. The next check will find it.
    }
  }

  Future<void> putOff(AppUpdate update) => _storage.putOffUpdate(update.version);

  /// Downloads [update], or returns the file straight away if it is already here, which it is
  /// when Android restarts the app after "Install unknown apps" was allowed.
  ///
  /// [onProgress] gets the bytes so far. Anything it throws stops the download.
  Future<File> download(AppUpdate update, {required void Function(int received) onProgress}) async {
    final folder = await _folder();
    final file = File('${folder.path}/streamkier-${update.version}.apk');
    if (await _isComplete(file, update)) return file;

    await _clearDownloads();
    await folder.create(recursive: true);

    final response =
        await _client.send(http.Request('GET', update.url)).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) throw HttpException('Download: ${response.statusCode}');
    final partial = File('${file.path}.part');
    final output = await partial.open(mode: FileMode.write);
    var received = 0;
    try {
      await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
        await output.writeFrom(chunk);
        onProgress(received += chunk.length);
      }
    } finally {
      await output.close();
    }
    if (!await _isComplete(partial, update)) {
      await partial.delete();
      throw const FileSystemException('The download is damaged');
    }
    return partial.rename(file.path);
  }

  // UpdateFileProvider in MainActivity.kt shares this folder with Android's installer.
  static Future<Directory> _folder() async =>
      Directory('${(await getTemporaryDirectory()).path}/updates');

  static Future<void> _clearDownloads() async {
    final folder = await _folder();
    if (await folder.exists()) await folder.delete(recursive: true);
  }

  static Future<bool> _isComplete(File file, AppUpdate update) async {
    if (!await file.exists() || await file.length() != update.size) return false;
    final expected = update.sha256;
    return expected == null || '${await sha256.bind(file.openRead()).first}' == expected;
  }

  /// Opens Android's installer, which asks the user to confirm.
  Future<void> install(File apk) => _channel.invokeMethod('install', apk.path);
}
