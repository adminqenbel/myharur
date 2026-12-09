import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ui_runtime_config.dart';
import 'supabase_config.dart';
import 'runtime_assets.dart';
import 'feature_flag_service.dart';
import '../widgets/ui_runtime_scope.dart';

/// Public presentation data, never credentials or executable code.
class UiRuntimeService extends ChangeNotifier {
  static final instance = UiRuntimeService();
  static const cacheKey = 'ui_runtime_v3';
  final Future<Map<String, dynamic>?> Function()? fetch;
  UiRuntimeService({this.fetch}) {
    RuntimeAssets.instance.addListener(notifyListeners);
  }
  @override
  void dispose() {
    RuntimeAssets.instance.removeListener(notifyListeners);
    super.dispose();
  }

  UiRuntimeSnapshot _current =
      UiRuntimeSnapshot(0, 15, UiRuntimeConfig.defaults);
  UiRuntimeSnapshot get current => _current;
  int _build = UiRuntimeConfig.minimumBuild;
  DateTime? _lastAttempt;
  Future<bool>? _pending;

  Future<void> initialize({int? build}) async {
    try {
      _build =
          build ?? int.parse((await PackageInfo.fromPlatform()).buildNumber);
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(cacheKey) ??
          prefs.getString('ui_runtime_v2') ??
          prefs.getString('ui_runtime_v1');
      if (saved != null &&
          utf8.encode(saved).length <= UiRuntimeConfig.maxBytes + 1024) {
        _current = UiRuntimeSnapshot.parse(jsonDecode(saved), _build);
        notifyListeners();
        if (_current.config.runtime != null &&
            _current.config.manifest.enabled) {
          unawaited(RuntimeAssets.instance.warm(_current.config.manifest));
        }
      }
    } catch (_) {
      /* Keep bundled UI when storage or cached schema is invalid. */
    }
  }

  Future<bool> refresh({bool force = false}) {
    if (_pending != null) return _pending!;
    if (!force &&
        _lastAttempt != null &&
        DateTime.now().difference(_lastAttempt!) < const Duration(minutes: 5)) {
      return Future.value(false);
    }
    _lastAttempt = DateTime.now();
    final task = _refresh();
    _pending = task;
    return task.whenComplete(() => _pending = null);
  }

  Future<bool> _refresh() async {
    unawaited(FeatureFlagService.refresh());
    try {
      final row = await (fetch != null ? fetch!() : _fetch())
          .timeout(const Duration(seconds: 6));
      if (row == null) return false;
      if (row['unchanged'] == true) return true;
      final next = UiRuntimeSnapshot.parse(row, _build);
      if (next.config.schema < _current.config.schema) return false;
      if (next.config.schema == _current.config.schema) {
        if (next.revision < _current.revision) return false;
        if (next.revision == _current.revision) return true;
      }
      _current = next;
      notifyListeners();
      if (next.config.runtime != null) {
        unawaited(RuntimeAssets.instance.warm(next.config.manifest));
      }
      try {
        await (await SharedPreferences.getInstance())
            .setString(cacheKey, jsonEncode(next.toJson()));
      } catch (_) {/* A storage failure must not break the running UI. */}
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> _fetch() async {
    final client = SupabaseConfig.client;
    if (client == null) return null;
    if (_build >= 17) {
      try {
        final meta = await client
            .from('ui_runtime_config_v3')
            .select('revision,min_build')
            .eq('id', 1)
            .maybeSingle();
        if (meta != null) {
          if (_current.config.schema == 3 &&
              meta['revision'] == _current.revision &&
              meta['min_build'] == _current.minBuild) {
            return {'unchanged': true};
          }
          return await client
              .from('ui_runtime_config_v3')
              .select('revision,min_build,document')
              .eq('id', 1)
              .maybeSingle();
        }
      } catch (_) {
        /* Retain the last good config or a compatible older channel. */
      }
    }
    if (_build >= 16) {
      try {
        final row = await client
            .from('ui_runtime_config_v2')
            .select('revision,min_build,document')
            .eq('id', 1)
            .maybeSingle();
        if (row != null) return row;
      } catch (_) {/* Retain cache or use the compatible home channel. */}
    }
    return await client
        .from('ui_runtime_config')
        .select('revision,min_build,document')
        .eq('id', 1)
        .maybeSingle();
  }
}

/// Refresh on launch, foreground and every five minutes while foregrounded.
class UiRuntimeHost extends StatefulWidget {
  final Widget child;
  const UiRuntimeHost({super.key, required this.child});
  @override
  State<UiRuntimeHost> createState() => _UiRuntimeHostState();
}

class _UiRuntimeHostState extends State<UiRuntimeHost>
    with WidgetsBindingObserver {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    _timer?.cancel();
    unawaited(UiRuntimeService.instance.refresh());
    _timer = Timer.periodic(
        const Duration(minutes: 5), (_) => UiRuntimeService.instance.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UiRuntimeScope(child: widget.child);
}
