import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../cache/game_cache_service.dart';

/// Current stage of the CYBUS official app update pipeline.
enum UpdateState {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  permissionNeeded,
  installing,
  error,
}

/// Parsed release manifest describing an official CYBUS app update.
class UpdateManifest {
  const UpdateManifest({
    required this.versionName,
    required this.buildNumber,
    required this.releaseNotes,
    this.minSupportedBuild = 0,
    this.isCritical = false,
    this.androidApkUrl,
    this.storeUrl,
    this.expectedBytes,
    this.publishedAt,
  });

  final String versionName;
  final int buildNumber;
  final int minSupportedBuild;
  final bool isCritical;
  final List<String> releaseNotes;
  final String? androidApkUrl;
  final String? storeUrl;
  final int? expectedBytes;
  final String? publishedAt;

  static UpdateManifest? tryParseJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final version = (decoded['versionName'] ?? decoded['version'])?.toString().trim();
      final build = (decoded['buildNumber'] as num?)?.toInt() ?? 0;
      if (version == null || version.isEmpty || build <= 0) return null;

      final rawNotes = decoded['releaseNotes'];
      final notes = <String>[];
      if (rawNotes is List) {
        for (final item in rawNotes) {
          final line = item.toString().trim();
          if (line.isNotEmpty) notes.add(line);
        }
      } else if (rawNotes is String && rawNotes.trim().isNotEmpty) {
        notes.addAll(
          rawNotes
              .split('\n')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty),
        );
      }

      return UpdateManifest(
        versionName: version,
        buildNumber: build,
        minSupportedBuild: ((decoded['minSupportedBuild'] as num?) ?? 0).toInt(),
        isCritical: (decoded['isCritical'] as bool?) ?? false,
        releaseNotes: notes,
        androidApkUrl: (decoded['androidApkUrl'] as String?)?.trim(),
        storeUrl: (decoded['storeUrl'] as String?)?.trim(),
        expectedBytes: (decoded['expectedBytes'] as num?)?.toInt(),
        publishedAt: (decoded['publishedAt'] as String?)?.trim(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Semantic + build-number comparison between local and remote versions.
bool isNewerVersion({
  required String currentVersion,
  required int currentBuild,
  required UpdateManifest remote,
}) {
  final localParts = _parseSemver(currentVersion);
  final remoteParts = _parseSemver(remote.versionName);

  for (int i = 0; i < 3; i++) {
    if (remoteParts[i] > localParts[i]) return true;
    if (remoteParts[i] < localParts[i]) return false;
  }
  return remote.buildNumber > currentBuild;
}

bool isCriticallyOutdated({
  required int currentBuild,
  required UpdateManifest remote,
}) {
  return remote.isCritical ||
      (remote.minSupportedBuild > 0 && currentBuild < remote.minSupportedBuild);
}

List<int> _parseSemver(String raw) {
  final clean = raw.split('+').first.split('-').first.trim();
  final parts = clean.split('.');
  final nums = <int>[0, 0, 0];
  for (int i = 0; i < 3 && i < parts.length; i++) {
    nums[i] = int.tryParse(parts[i]) ?? 0;
  }
  return nums;
}

/// Manages official platform update checks, package downloads, and install handoff
/// without ever altering local player profiles or saved game states.
class AppUpdateController extends ChangeNotifier {
  AppUpdateController({
    required this.cache,
    String fallbackVersion = '2.0.0',
    int fallbackBuild = 2,
    Future<String> Function(Uri uri)? manifestFetcher,
    MethodChannel? channel,
  })  : _currentVersion = fallbackVersion,
        _currentBuild = fallbackBuild,
        _manifestFetcher = manifestFetcher,
        _channel = channel ?? const MethodChannel('cybus/updater');

  final AppCacheController cache;
  final Future<String> Function(Uri uri)? _manifestFetcher;
  final MethodChannel _channel;

  String _currentVersion;
  int _currentBuild;
  String? _nativeCacheDir;

  UpdateState _state = UpdateState.idle;
  UpdateManifest? _availableUpdate;
  double _downloadProgress = 0;
  int _downloadedBytes = 0;
  int? _totalBytes;
  String? _downloadedApkPath;
  String? _errorMessage;
  bool _criticalRequired = false;
  HttpClient? _activeClient;
  bool _disposed = false;

  UpdateState get state => _state;
  String get currentVersion => _currentVersion;
  int get currentBuild => _currentBuild;
  UpdateManifest? get availableUpdate => _availableUpdate;
  double get downloadProgress => _downloadProgress;
  int get downloadedBytes => _downloadedBytes;
  int? get totalBytes => _totalBytes;
  String? get downloadedApkPath => _downloadedApkPath;
  String? get errorMessage => _errorMessage;
  bool get isCriticalUpdate => _criticalRequired;

  /// True when the home banner should surface an update prompt to the player.
  bool get shouldShowBanner {
    if (_availableUpdate == null) return false;
    if (_criticalRequired) return true;
    if (_state == UpdateState.downloading ||
        _state == UpdateState.readyToInstall ||
        _state == UpdateState.permissionNeeded) {
      return true;
    }
    if (_state == UpdateState.available) {
      return cache.dismissedUpdateVersion != _availableUpdate!.versionName;
    }
    return false;
  }

  Future<void> syncPlatformVersion() async {
    if (kIsWeb) return;
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('getAppInfo');
      if (info == null) return;
      final v = info['versionName'] as String?;
      final b = (info['buildNumber'] as num?)?.toInt();
      final dir = info['cacheDir'] as String?;
      if (v != null && v.isNotEmpty) _currentVersion = v;
      if (b != null && b > 0) _currentBuild = b;
      if (dir != null && dir.isNotEmpty) _nativeCacheDir = dir;
      _safeNotify();
    } catch (_) {
      // Safe fallback in unit tests or non-Android targets.
    }
  }

  /// Checks the configured official HTTPS release manifest.
  /// When [silent] is true, offline/network errors settle quietly to [idle].
  Future<void> checkForUpdates({bool silent = false}) async {
    if (_state == UpdateState.checking || _state == UpdateState.downloading) {
      return;
    }

    await syncPlatformVersion();
    _errorMessage = null;
    if (!silent) {
      _state = UpdateState.checking;
      _safeNotify();
    }

    final uri = Uri.tryParse(cache.manifestUrl);
    if (uri == null || uri.scheme != 'https') {
      if (silent) {
        _state = UpdateState.idle;
      } else {
        _state = UpdateState.error;
        _errorMessage = 'Invalid HTTPS update feed URL.';
      }
      _safeNotify();
      return;
    }

    try {
      final raw = await _fetchManifest(uri);
      await cache.setLastUpdateCheckIso(DateTime.now().toIso8601String());

      final manifest = UpdateManifest.tryParseJson(raw);
      if (manifest == null) {
        if (silent) {
          _state = UpdateState.idle;
        } else {
          _state = UpdateState.error;
          _errorMessage = 'Could not read release manifest format.';
        }
        _safeNotify();
        return;
      }

      if (isNewerVersion(
        currentVersion: _currentVersion,
        currentBuild: _currentBuild,
        remote: manifest,
      )) {
        _availableUpdate = manifest;
        _criticalRequired = isCriticallyOutdated(
          currentBuild: _currentBuild,
          remote: manifest,
        );
        _state = UpdateState.available;
      } else {
        _availableUpdate = null;
        _criticalRequired = false;
        _state = silent ? UpdateState.idle : UpdateState.upToDate;
      }
      _safeNotify();
    } on SocketException {
      _handleCheckError(
        silent: silent,
        message: 'You are offline. Connect to the internet to check for CYBUS updates.',
      );
    } on TimeoutException {
      _handleCheckError(
        silent: silent,
        message: 'Update check timed out. All offline games remain unaffected.',
      );
    } catch (e) {
      _handleCheckError(
        silent: silent,
        message: 'Unable to check updates right now ($e).',
      );
    }
  }

  void _handleCheckError({required bool silent, required String message}) {
    if (silent) {
      _state = UpdateState.idle;
      _errorMessage = null;
    } else {
      _state = UpdateState.error;
      _errorMessage = message;
    }
    _safeNotify();
  }

  Future<String> _fetchManifest(Uri uri) async {
    if (_manifestFetcher != null) {
      return _manifestFetcher(uri);
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 8));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('Server returned HTTP ${response.statusCode}', uri: uri);
      }
      return await utf8.decodeStream(response).timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
    }
  }

  /// Dismisses notification for an optional release so the user is never nagged.
  Future<void> dismissOptionalUpdate() async {
    final update = _availableUpdate;
    if (update == null || _criticalRequired) return;
    await cache.setDismissedUpdateVersion(update.versionName);
    _safeNotify();
  }

  /// Downloads official APK or opens the official release/store URL depending on platform.
  Future<void> startUpdate() async {
    final update = _availableUpdate;
    if (update == null) return;

    if (!kIsWeb && Platform.isAndroid && update.androidApkUrl != null) {
      final uri = Uri.tryParse(update.androidApkUrl!);
      if (uri == null || uri.scheme != 'https') {
        _state = UpdateState.error;
        _errorMessage = 'Official update download link must use HTTPS.';
        _safeNotify();
        return;
      }
      await _downloadApkSafely(uri, update);
      return;
    }

    final store = update.storeUrl ?? update.androidApkUrl;
    if (store != null) {
      await openOfficialUrl(store);
    }
  }

  Future<void> _downloadApkSafely(Uri uri, UpdateManifest update) async {
    _errorMessage = null;
    _downloadProgress = 0;
    _downloadedBytes = 0;
    _totalBytes = update.expectedBytes;
    _state = UpdateState.downloading;
    _safeNotify();

    final baseDir = _nativeCacheDir ?? Directory.systemTemp.path;
    final updatesDir = Directory('$baseDir${Platform.pathSeparator}cybus_updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }

    final safeVer = update.versionName.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final finalPath =
        '${updatesDir.path}${Platform.pathSeparator}cybus_$safeVer.apk';
    final partPath = '$finalPath.part';
    final partFile = File(partPath);
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    _activeClient = client;
    IOSink? sink;

    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('Download failed with HTTP ${response.statusCode}');
      }

      if (response.contentLength > 0) {
        _totalBytes = response.contentLength;
      }

      sink = partFile.openWrite();
      int lastReportedPct = -1;

      await for (final chunk in response) {
        if (_disposed) break;
        sink.add(chunk);
        _downloadedBytes += chunk.length;
        if (_totalBytes != null && _totalBytes! > 0) {
          _downloadProgress = (_downloadedBytes / _totalBytes!).clamp(0.0, 1.0);
          final pct = (_downloadProgress * 100).round();
          if (pct != lastReportedPct) {
            lastReportedPct = pct;
            _safeNotify();
          }
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (_disposed) return;

      if (update.expectedBytes != null &&
          update.expectedBytes! > 0 &&
          _downloadedBytes != update.expectedBytes!) {
        throw const HttpException('Downloaded package size mismatch (interrupted).');
      }

      final destFile = File(finalPath);
      if (await destFile.exists()) {
        await destFile.delete();
      }
      await partFile.rename(finalPath);
      _downloadedApkPath = finalPath;
      _downloadProgress = 1.0;
      _state = UpdateState.readyToInstall;
      _safeNotify();

      await triggerAndroidInstall();
    } catch (e) {
      await sink?.close();
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      _state = UpdateState.error;
      _errorMessage =
          'Download interrupted ($e). Your saved games & profile are safe.';
      _safeNotify();
    } finally {
      client.close(force: true);
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }
  }

  /// Uses official Android PackageInstaller / FileProvider flow via platform channel.
  /// Requests unknown-app-sources permission via Android Settings when required.
  Future<void> triggerAndroidInstall() async {
    final path = _downloadedApkPath;
    if (path == null || !File(path).existsSync()) {
      _state = UpdateState.error;
      _errorMessage = 'Update package not found. Please retry download.';
      _safeNotify();
      return;
    }

    try {
      final allowed =
          await _channel.invokeMethod<bool>('canInstallPackages') ?? false;
      if (!allowed) {
        _state = UpdateState.permissionNeeded;
        _safeNotify();
        return;
      }
      _state = UpdateState.installing;
      _safeNotify();
      await _channel.invokeMethod<bool>(
        'installApk',
        <String, dynamic>{'path': path},
      );
      _state = UpdateState.readyToInstall;
      _safeNotify();
    } on PlatformException catch (e) {
      _state = UpdateState.error;
      _errorMessage = e.message ?? 'Android could not launch the package installer.';
      _safeNotify();
    }
  }

  Future<void> openInstallPermissionSettings() async {
    try {
      await _channel.invokeMethod<bool>('openInstallPermissionSettings');
    } catch (_) {}
  }

  Future<void> openOfficialUrl(String url) async {
    try {
      await _channel.invokeMethod<bool>(
        'openUrl',
        <String, dynamic>{'url': url},
      );
    } catch (_) {}
  }

  void cancelDownload() {
    _activeClient?.close(force: true);
    _activeClient = null;
    if (_state == UpdateState.downloading) {
      _state = _availableUpdate != null ? UpdateState.available : UpdateState.idle;
      _errorMessage = 'Download cancelled.';
      _safeNotify();
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _activeClient?.close(force: true);
    super.dispose();
  }
}
