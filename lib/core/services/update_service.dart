import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import '../util/secure_log.dart';
import 'supabase_config.dart';

// ==============================================================================
// GitHub's verified release manifest announces new builds automatically.
// The original database's app_config remains the minimum-version/admin policy.
// The app compares its own build number to the combined policy:
//   build < min_supported_build -> blocking page      build < latest_build -> dismissible popup
// If the row cannot be read (offline, backend down) the app keeps working: an outage must never lock
// everybody out.
// ==============================================================================
enum UpdateLevel { none, available, required }

class UpdateInfo {
  final int latestBuild;
  final int minSupportedBuild;
  final String? url;
  final String? messageEn;
  final String? messageTa;
  const UpdateInfo(
      {required this.latestBuild,
      required this.minSupportedBuild,
      this.url,
      this.messageEn,
      this.messageTa});

  factory UpdateInfo.fromJson(Map<String, dynamic> j) => UpdateInfo(
        latestBuild: (j['latest_build'] as num?)?.toInt() ?? 0,
        minSupportedBuild: (j['min_supported_build'] as num?)?.toInt() ?? 0,
        url: j['update_url'] as String?,
        messageEn: j['message_en'] as String?,
        messageTa: j['message_ta'] as String?,
      );

  static UpdateInfo? combine({UpdateInfo? policy, UpdateInfo? release}) {
    if (policy == null && release == null) return null;
    final source =
        release != null && release.latestBuild > (policy?.latestBuild ?? 0)
            ? release
            : policy ?? release!;
    final minimum = policy?.minSupportedBuild ?? 0;
    return UpdateInfo(
      latestBuild: source.latestBuild < minimum ? minimum : source.latestBuild,
      minSupportedBuild: minimum,
      url: source.url ?? UpdateService.releasePage,
      messageEn: source.messageEn,
      messageTa: source.messageTa,
    );
  }

  UpdateLevel levelFor(int build) {
    if (build < minSupportedBuild) return UpdateLevel.required;
    if (build < latestBuild) return UpdateLevel.available;
    return UpdateLevel.none;
  }

  String? message(String languageCode) {
    final m = languageCode == 'ta' ? messageTa : messageEn;
    return (m == null || m.trim().isEmpty) ? null : m.trim();
  }
}

class UpdateService {
  static const releasePage =
      'https://github.com/adminqenbel/myharur/releases/latest';
  static const releaseManifest = '$releasePage/download/release-manifest.json';
  static const releaseSignerSha256 =
      'ba62a3f9f02bbe9c7541be0411bb6e19506363196958b1609e251655d2136620';
  static final ValueNotifier<UpdateLevel> level =
      ValueNotifier(UpdateLevel.none);
  static UpdateInfo? info;

  /// A manual check owns its update sheet, avoiding a second automatic dialog.
  static bool suppressOptionalPrompt = false;
  static DateTime? _lastCheck;
  static const _minGap = Duration(hours: 1);
  static bool _checking = false;

  /// Accept only production metadata for our package and permanent signer.
  static UpdateInfo? parseReleaseManifest(Map<String, dynamic> manifest) {
    if (manifest['package_id'] != 'com.myharur.app' ||
        manifest['production_compatible'] != true ||
        manifest['expected_signer_sha256'] != releaseSignerSha256) {
      return null;
    }
    final files = manifest['files'];
    if (files is! List) return null;
    final universal = files
        .whereType<Map>()
        .where((file) => file['file'] == 'myharur.apk')
        .toList();
    if (universal.length != 1) return null;
    final file = universal.single;
    final build = file['build'];
    if (file['signer_sha256'] != releaseSignerSha256 ||
        build is! int ||
        build <= 0 ||
        file['sha256'] is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(file['sha256'] as String)) {
      return null;
    }
    return UpdateInfo(
        latestBuild: build, minSupportedBuild: 0, url: releasePage);
  }

  static Future<UpdateInfo?> fetchPublishedRelease(
      {http.Client? client}) async {
    final manifest = await fetchReleaseManifest(client: client);
    return manifest == null ? null : parseReleaseManifest(manifest);
  }

  /// Shared, bounded metadata fetch for update discovery and native downloads.
  static Future<Map<String, dynamic>?> fetchReleaseManifest(
      {http.Client? client}) async {
    final connection = client ?? http.Client();
    try {
      final response = await connection
          .send(http.Request('GET', Uri.parse(releaseManifest)))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200 || (response.contentLength ?? 0) > 65536) {
        return null;
      }
      final content = await (() async {
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > 65536) {
            throw const FormatException('Release metadata too large');
          }
          bytes.add(chunk);
        }
        return jsonDecode(utf8.decode(bytes.takeBytes()));
      })()
          .timeout(const Duration(seconds: 8));
      return content is Map<String, dynamic> &&
              parseReleaseManifest(content) != null
          ? content
          : null;
    } catch (_) {
      return null; // Offline or unpublished metadata must never block the app.
    } finally {
      if (client == null) connection.close();
    }
  }

  static Future<UpdateInfo?> _readPolicy() async {
    try {
      final row = await SupabaseConfig.client!
          .from('app_config')
          .select()
          .eq('id', 1)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));
      return row == null ? null : UpdateInfo.fromJson(row);
    } catch (_) {
      return null;
    }
  }

  /// Checks both sources at startup/resume, at most once an hour unless forced.
  static Future<bool> check({bool force = false}) async {
    final client = SupabaseConfig.client;
    if (client == null) return false;
    if (_checking) return false;
    final last = _lastCheck;
    if (!force && last != null && DateTime.now().difference(last) < _minGap) {
      return true;
    }
    _checking = true;
    try {
      final sources =
          await Future.wait([_readPolicy(), fetchPublishedRelease()]);
      final resolved =
          UpdateInfo.combine(policy: sources[0], release: sources[1]);
      if (resolved == null) return false;
      final build =
          int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      info = resolved;
      level.value = info!.levelFor(build);
      _lastCheck = DateTime.now();
      return true;
    } catch (e) {
      secureLog('[UPDATE] check skipped: $e'); // fail open
      return false;
    } finally {
      _checking = false;
    }
  }

  @visibleForTesting
  static void debugSet(UpdateLevel l, UpdateInfo? i) {
    info = i;
    level.value = l;
  }
}
