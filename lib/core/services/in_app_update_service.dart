import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'update_service.dart';

/// Public release metadata only. The native installer independently verifies
/// the downloaded package and its installed signing identity before installation.
class UpdateArtifact {
  final String url;
  final String sha256;
  final int bytes;
  final int build;
  const UpdateArtifact(this.url, this.sha256, this.bytes, this.build);

  Map<String, Object> toJson() =>
      {'url': url, 'sha256': sha256, 'bytes': bytes, 'build': build};

  static UpdateArtifact? select(Map<String, dynamic> manifest,
      {required List<String> abis,
      required int sdk,
      required int minimumBuild}) {
    if (UpdateService.parseReleaseManifest(manifest) == null) return null;
    final tag = manifest['release_tag'];
    if (tag is! String || !RegExp(r'^v\d+\.\d+\.\d+\+\d+-\d+$').hasMatch(tag)) {
      return null;
    }
    final build = (manifest['files'] as List)
        .whereType<Map>()
        .singleWhere((f) => f['file'] == 'myharur.apk')['build'] as int;
    if (build < minimumBuild || !tag.contains('+$build-')) return null;
    const variants = {
      'arm64-v8a': 'app-arm64-v8a-release.apk',
      'armeabi-v7a': 'app-armeabi-v7a-release.apk',
      'x86_64': 'app-x86_64-release.apk',
    };
    for (final name in [
      ...abis.map((abi) => variants[abi]).whereType<String>(),
      'myharur.apk'
    ]) {
      final matches = (manifest['files'] as List)
          .whereType<Map>()
          .where((f) => f['file'] == name)
          .toList();
      if (matches.length != 1) continue;
      final file = matches.single;
      final size = file['bytes'];
      final minSdk = file['min_sdk'];
      final architectures = file['abis'];
      final checksum = file['sha256'];
      if (file['build'] != build ||
          file['signer_sha256'] != UpdateService.releaseSignerSha256 ||
          size is! int ||
          size < 1 ||
          size > 150 * 1024 * 1024 ||
          minSdk is! int ||
          minSdk > sdk ||
          minSdk < 1 ||
          architectures is! List ||
          !abis.any(architectures.contains) ||
          checksum is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(checksum)) {
        continue;
      }
      final uri = Uri(scheme: 'https', host: 'github.com', pathSegments: [
        'adminqenbel',
        'myharur',
        'releases',
        'download',
        tag,
        name
      ]);
      return UpdateArtifact(uri.toString(), checksum, size, build);
    }
    return null;
  }
}

class InAppUpdateService {
  static const channel = MethodChannel('com.myharur.app/updater');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Map<String, dynamic>> status() async =>
      Map<String, dynamic>.from(await channel.invokeMapMethod('status') ?? {});

  static Future<Map<String, dynamic>> download() async {
    final device = await channel.invokeMapMethod<String, dynamic>('device');
    final manifest = await UpdateService.fetchReleaseManifest();
    if (manifest == null || device == null) {
      throw const FormatException('Release unavailable');
    }
    final artifact = UpdateArtifact.select(manifest,
        abis: List<String>.from(device['abis'] as List),
        sdk: device['sdk'] as int,
        minimumBuild: UpdateService.info?.latestBuild ?? 1);
    if (artifact == null) throw const FormatException('No compatible release');
    return Map<String, dynamic>.from(
        await channel.invokeMapMethod('start', artifact.toJson()) ?? {});
  }

  static Future<String?> install() => channel.invokeMethod<String>('install');
  static Future<void> cancel() => channel.invokeMethod<void>('cancel');
}
