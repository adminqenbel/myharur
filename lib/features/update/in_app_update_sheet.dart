import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/services/in_app_update_service.dart';
import '../../core/services/update_service.dart';
import '../../core/util/safe_launch.dart';

/// Android owns the download and final confirmation; the app owns the UI.
Future<void> openAppUpdate(BuildContext context) async {
  if (!InAppUpdateService.supported) {
    await safeLaunch(UpdateService.info?.url ?? UpdateService.releasePage);
    return;
  }
  await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const InAppUpdateSheet());
}

Future<void> checkForAppUpdate(BuildContext context) async {
  if (UpdateService.suppressOptionalPrompt) return;
  UpdateService.suppressOptionalPrompt = true;
  try {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(context.t.updateChecking)));
    final ok = await UpdateService.check(force: true);
    if (!context.mounted) return;
    messenger.hideCurrentSnackBar();
    if (!ok) {
      messenger
          .showSnackBar(SnackBar(content: Text(context.t.updateCheckFailed)));
    } else if (UpdateService.level.value == UpdateLevel.none) {
      messenger.showSnackBar(SnackBar(content: Text(context.t.updateCurrent)));
    } else {
      await openAppUpdate(context);
    }
  } finally {
    UpdateService.suppressOptionalPrompt = false;
  }
}

class InAppUpdateSheet extends StatefulWidget {
  const InAppUpdateSheet({super.key});

  @override
  State<InAppUpdateSheet> createState() => _InAppUpdateSheetState();
}

class _InAppUpdateSheetState extends State<InAppUpdateSheet>
    with WidgetsBindingObserver {
  Map<String, dynamic> _snapshot = const {'state': 'loading'};
  Timer? _timer;
  bool _working = false;
  String? _installMessage;
  String get _state => _snapshot['state'] as String? ?? 'failed';
  bool get _downloading => _state == 'downloading' || _state == 'paused';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _poll();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _accept(Map<String, dynamic> status) {
    if (!mounted) return;
    setState(() => _snapshot = status);
    _timer?.cancel();
    _timer = _downloading &&
            (WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed ||
                WidgetsBinding.instance.lifecycleState == null)
        ? Timer.periodic(const Duration(seconds: 2), (_) => _poll())
        : null;
  }

  Future<void> _poll() async {
    if (_working) return;
    _working = true;
    try {
      var status = await InAppUpdateService.status();
      if (status['build'] is num &&
          (status['build'] as num) < (UpdateService.info?.latestBuild ?? 0)) {
        await InAppUpdateService.cancel();
        status = const {'state': 'idle'};
      }
      _accept(status);
    } catch (_) {
      _accept(const {'state': 'failed'});
    } finally {
      _working = false;
    }
  }

  Future<void> _download() async {
    if (_working) return;
    _working = true;
    _installMessage = null;
    _accept(const {'state': 'loading'});
    try {
      _accept(await InAppUpdateService.download());
    } catch (_) {
      _accept(const {'state': 'failed'});
    } finally {
      _working = false;
    }
  }

  Future<void> _install() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final result = await InAppUpdateService.install();
      if (mounted) setState(() => _installMessage = result);
    } catch (_) {
      _installMessage = null;
      _accept(const {'state': 'failed'});
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _cancel() async {
    if (_working) return;
    _working = true;
    try {
      await InAppUpdateService.cancel();
      _accept(const {'state': 'idle'});
    } catch (_) {
      _accept(const {'state': 'failed'});
    } finally {
      _working = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final received = (_snapshot['received'] as num?)?.toDouble() ?? 0;
    final total = (_snapshot['total'] as num?)?.toDouble() ?? 0;
    final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.system_update_rounded, size: 44),
          const SizedBox(height: 12),
          Text(t.updateAvailableTitle,
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(t.updateInstallHelp, textAlign: TextAlign.center),
          const SizedBox(height: 20),
          if (_state == 'loading') const CircularProgressIndicator(),
          if (_downloading) ...[
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 10),
            Text(_state == 'paused' ? t.updatePaused : t.updateDownloading,
                textAlign: TextAlign.center),
            if (total > 0)
              Text('${(received / 1048576).toStringAsFixed(1)} / '
                  '${(total / 1048576).toStringAsFixed(1)} MB · '
                  '${((progress ?? 0) * 100).floor()}%'),
            TextButton(onPressed: _cancel, child: Text(t.updateCancelDownload)),
          ],
          if (_state == 'failed') ...[
            Text(t.updateDownloadFailed, textAlign: TextAlign.center),
            const SizedBox(height: 12),
          ],
          if (_state == 'idle' || _state == 'failed')
            FilledButton.icon(
                onPressed: _download,
                icon: const Icon(Icons.download_rounded),
                label: Text(t.updateDownload)),
          if (_state == 'ready') ...[
            Text(
                _installMessage == 'permission'
                    ? t.updateAllowInstall
                    : _installMessage == 'installer'
                        ? t.updateInstallerOpened
                        : t.updateInstallHelp,
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
                onPressed: _working ? null : _install,
                icon: const Icon(Icons.install_mobile_rounded),
                label: Text(t.updateInstall)),
          ],
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t.updateClose)),
        ]),
      ),
    );
  }
}
