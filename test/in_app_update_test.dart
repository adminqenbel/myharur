import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myharur/core/l10n/locale_controller.dart';
import 'package:myharur/core/services/in_app_update_service.dart';
import 'package:myharur/core/services/update_service.dart';
import 'package:myharur/features/update/in_app_update_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Map<String, dynamic> file(String name, List<String> abis) => {
        'file': name,
        'build': 18,
        'version': '1.3.0',
        'bytes': 22000000,
        'min_sdk': 24,
        'abis': abis,
        'signer_sha256': UpdateService.releaseSignerSha256,
        'sha256': List.filled(64, 'a').join(),
      };
  Map<String, dynamic> manifest() => {
        'package_id': 'com.myharur.app',
        'production_compatible': true,
        'expected_signer_sha256': UpdateService.releaseSignerSha256,
        'release_tag': 'v1.3.0+18-30',
        'files': [
          file('myharur.apk', ['arm64-v8a', 'armeabi-v7a', 'x86_64']),
          file('app-arm64-v8a-release.apk', ['arm64-v8a']),
          file('app-armeabi-v7a-release.apk', ['armeabi-v7a']),
          file('app-x86_64-release.apk', ['x86_64']),
        ],
      };
  UpdateArtifact? select(Map<String, dynamic> doc,
          {int sdk = 35,
          int min = 18,
          List<String> abis = const ['arm64-v8a', 'armeabi-v7a']}) =>
      UpdateArtifact.select(doc, abis: abis, sdk: sdk, minimumBuild: min);

  test('downloads the first compatible ABI from an immutable release URL', () {
    final artifact = select(manifest())!;
    final uri = Uri.parse(artifact.url);
    expect(uri.host, 'github.com');
    expect(uri.path,
        '/adminqenbel/myharur/releases/download/v1.3.0+18-30/app-arm64-v8a-release.apk');
    expect(artifact.build, 18);
    expect(artifact.bytes, 22000000);
    expect(select(manifest(), abis: ['x86_64'])!.url,
        endsWith('/app-x86_64-release.apk'));
    final universal = manifest();
    (universal['files'] as List).removeAt(1);
    expect(select(universal)!.url, endsWith('/app-armeabi-v7a-release.apk'));
    expect(
        select(universal, abis: ['arm64-v8a'])!.url, endsWith('/myharur.apk'));
  });

  test('refuses stale builds, unsupported SDKs and foreign or moving releases',
      () {
    expect(select(manifest(), min: 19), isNull);
    expect(select(manifest(), sdk: 23), isNull);
    expect(select(manifest(), abis: ['unknown']), isNull);
    for (final tag in [
      null,
      'latest',
      '../v1.3.0+18-30',
      'v1.3.0+17-29',
      'https://evil.test/apk'
    ]) {
      expect(select({...manifest(), 'release_tag': tag}), isNull);
    }
    expect(select({...manifest(), 'package_id': 'evil.app'}), isNull);
    expect(select({...manifest(), 'expected_signer_sha256': 'other'}), isNull);
  });

  test('refuses invalid size, checksum, signer and build on every artifact',
      () {
    for (final change in [
      {'bytes': 151 * 1024 * 1024},
      {'bytes': -1},
      {'bytes': '1'},
      {'sha256': 'bad'},
      {'signer_sha256': 'other'},
      {'build': 17},
      {'min_sdk': 99},
      {'abis': []},
    ]) {
      final doc = manifest();
      doc['files'] =
          (doc['files'] as List).map((f) => {...f as Map, ...change}).toList();
      expect(select(doc), isNull, reason: change.toString());
    }
  });

  Future<void> pumpSheet(WidgetTester tester) =>
      tester.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: LocaleController.supported,
        home: Scaffold(body: InAppUpdateSheet()),
      ));
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(InAppUpdateService.channel, null);
    UpdateService.debugSet(UpdateLevel.none, null);
  });

  testWidgets(
      'a persisted download shows progress, can cancel and never opens a browser',
      (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(InAppUpdateService.channel,
        (call) async {
      calls.add(call.method);
      if (call.method == 'status') {
        return {
          'state': 'downloading',
          'received': 5 * 1048576,
          'total': 20 * 1048576,
          'build': 18
        };
      }
      return null;
    });
    await pumpSheet(tester);
    await tester.pump();
    expect(find.text('5.0 / 20.0 MB · 25%'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Cancel download'));
    await tester.pump();
    expect(calls, ['status', 'cancel']);
    expect(find.text('Download update'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'verified download uses native installation and explains Android permission',
      (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(InAppUpdateService.channel,
        (call) async {
      calls.add(call.method);
      if (call.method == 'status') return {'state': 'ready', 'build': 18};
      if (call.method == 'install') return 'permission';
      throw PlatformException(code: 'unexpected');
    });
    await pumpSheet(tester);
    await tester.pump();
    await tester.tap(find.text('Install update'));
    await tester.pump();
    expect(calls, ['status', 'install']);
    expect(find.textContaining('Allow MyHarur'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rejects persisted downloads older than the mandatory policy',
      (tester) async {
    UpdateService.debugSet(UpdateLevel.required,
        const UpdateInfo(latestBuild: 18, minSupportedBuild: 18));
    final calls = <String>[];
    messenger.setMockMethodCallHandler(InAppUpdateService.channel,
        (call) async {
      calls.add(call.method);
      if (call.method == 'status') return {'state': 'ready', 'build': 17};
      return null;
    });
    await pumpSheet(tester);
    await tester.pump();
    expect(calls, ['status', 'cancel']);
    expect(find.text('Install update'), findsNothing);
    expect(find.text('Download update'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'native failure stays in app with retry instead of a GitHub redirect',
      (tester) async {
    messenger.setMockMethodCallHandler(InAppUpdateService.channel, (_) async {
      throw PlatformException(code: 'update_failed');
    });
    await pumpSheet(tester);
    await tester.pump();
    expect(find.textContaining('Could not download or verify'), findsOneWidget);
    expect(find.text('Download update'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
