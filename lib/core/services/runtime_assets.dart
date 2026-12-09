import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../models/runtime_manifest.dart';
import 'supabase_config.dart';
import 'runtime_asset_disk_stub.dart'
    if (dart.library.io) 'runtime_asset_disk_io.dart' as disk;

/// Immutable, hash-verified managed assets. Two downloads, 8 MiB encoded cache,
/// bounded image dimensions and at most three font registrations per process.
class RuntimeAssets extends ChangeNotifier {
  static final instance = RuntimeAssets();
  final http.Client _client;
  final bool useDisk;
  final Future<(int,int)> Function(Uint8List)? imageDimensions;
  RuntimeAssets({http.Client? client, this.useDisk = true, this.imageDimensions})
      : _client = client ?? http.Client();
  final Map<String, Uint8List> _bytes = {};
  final Map<String, double> _ratios = {};
  final Set<String> _fonts = {};
  final Map<String, Future<void>> _pending = {};
  int _generation = 0;

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Uint8List? bytesFor(Map<String, dynamic>? asset) =>
      asset == null ? null : _bytes[asset['sha256']];
  double? ratioFor(Map<String, dynamic>? asset) =>
      asset == null ? null : _ratios[asset['sha256']];
  String? fontFor(Map<String, dynamic>? asset) =>
      asset != null && _fonts.contains(asset['sha256'])
          ? 'Runtime_${(asset['sha256'] as String).substring(0, 16)}'
          : null;

  Future<void> warm(RuntimeManifest manifest, {bool preview = false}) async {
    final generation = preview ? _generation : ++_generation;
    final entries = (manifest.enabled ? manifest.assets.values : <dynamic>[])
        .cast<Map<String, dynamic>>()
        .toList();
    if (!preview) {
      final keep = entries.map((a) => a['sha256']).toSet();
      _bytes.removeWhere((key, _) => !keep.contains(key));
      _ratios.removeWhere((key, _) => !keep.contains(key));
    }
    var index = 0;
    Future<void> worker() async {
      while (index < entries.length && generation == _generation) {
        final a = entries[index++];
        final hash = a['sha256'] as String;
        if (_bytes.containsKey(hash)) continue;
        await (_pending[hash] ??=
            _load(a).whenComplete(() { _pending.remove(hash); }));
      }
    }

    await Future.wait([worker(), worker()]);
  }

  Future<(int,int)> _dimensions(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try { final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try { return (descriptor.width,descriptor.height); } finally { descriptor.dispose(); }
    } finally { buffer.dispose(); }
  }

  Future<void> _load(Map<String, dynamic> asset) async {
    try {
      final hash = asset['sha256'] as String;
      final expected = asset['bytes'] as int;
      if (asset['kind'] == 'font' &&
          _fonts.length >= 3 &&
          !_fonts.contains(hash)) {
        return;
      }
      var bytes = useDisk
          ? await disk
              .readAsset(hash, expected)
              .timeout(const Duration(seconds: 2), onTimeout: () => null)
          : null;
      if (bytes != null && sha256.convert(bytes).toString() != hash) {
        bytes = null;
      }
      if (bytes == null) {
        final uri = Uri.parse(
            '${SupabaseConfig.url}/storage/v1/object/public/ui-runtime-assets/${asset['path']}');
        final request = http.Request('GET', uri)..followRedirects = false;
        final response =
            await _client.send(request).timeout(const Duration(seconds: 8));
        if (response.statusCode != 200 ||
            (response.contentLength != null &&
                response.contentLength != expected)) {
          return;
        }
        final buffer = BytesBuilder(copy: false);
        var length = 0;
        await for (final chunk
            in response.stream.timeout(const Duration(seconds: 8))) {
          length += chunk.length;
          if (length > expected) return;
          buffer.add(chunk);
        }
        bytes = buffer.takeBytes();
        if (bytes.length != expected ||
            sha256.convert(bytes).toString() != hash) {
          return;
        }
      }
      if (!_bytes.containsKey(hash) &&
          _bytes.values.fold<int>(0, (n, b) => n + b.length) + bytes.length >
              8388608) {
        return;
      }
      if (asset['kind'] == 'font') {
        if (_fonts.length >= 3 ||
            bytes.length < 100 ||
            !(bytes[0] == 0 && bytes[1] == 1 ||
                String.fromCharCodes(bytes.take(4)) == 'OTTO')) {
          return;
        }
        final loader = FontLoader('Runtime_${hash.substring(0, 16)}')
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load().timeout(const Duration(seconds: 3));
        _fonts.add(hash);
      } else {
        final dimensions = await (imageDimensions?.call(bytes) ?? _dimensions(bytes)).timeout(const Duration(seconds:3));
        if (dimensions.$1 < 1 || dimensions.$2 < 1 || dimensions.$1 > 4096 || dimensions.$2 > 4096 ||
            dimensions.$1 * dimensions.$2 > 8388608) {
          return;
        }
        _ratios[hash] = dimensions.$1 / dimensions.$2;
      }
      _bytes[hash] = bytes;
      notifyListeners();
      if (useDisk) {
        await disk
            .writeAsset(hash, bytes)
            .timeout(const Duration(seconds: 2), onTimeout: () => null);
      }
    } catch (_) {
      /* Keep bundled imagery/font; never download executable code. */
    }
  }
}
