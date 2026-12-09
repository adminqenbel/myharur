import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:myharur/core/l10n/locale_controller.dart';
import 'package:myharur/core/models/ui_runtime_config.dart';
import 'package:myharur/core/services/feature_flag_service.dart';
import 'package:myharur/core/services/ui_runtime_service.dart';
import 'package:myharur/features/home/home_page.dart';

Map<String, dynamic> row(int revision,
        {UiRuntimeConfig? config, int minBuild = 15}) =>
    {
      'revision': revision,
      'min_build': minBuild,
      'document': (config ?? UiRuntimeConfig.defaults).toJson(),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('rejects executable/unknown config, unsafe actions and future schema',
      () {
    final document = UiRuntimeConfig.defaults.toJson();
    expect(() => UiRuntimeConfig.parse({...document, 'script': 'alert(1)'}),
        throwsFormatException);
    expect(() => UiRuntimeConfig.parse({...document, 'schema': 2}),
        throwsFormatException);
    expect(
        () => UiRuntimeConfig.parse({
              ...document,
              'blocks': [
                {
                  'id': 'news',
                  'type': 'news',
                  'visible': true,
                  'action': 'https://evil.example'
                },
              ]
            }),
        throwsFormatException);
    expect(
        () => UiRuntimeConfig.parse({
              ...document,
              'blocks': [
                {
                  'id': 'news',
                  'type': 'news',
                  'visible': true,
                  'query': 'auth.users'
                },
              ]
            }),
        throwsFormatException);
  });

  test('rejects duplicate sections, an empty home and unbounded content', () {
    final doc = UiRuntimeConfig.defaults.toJson();
    final news = {'id': 'news', 'type': 'news', 'visible': true};
    for (final blocks in [
      [],
      [news, news],
      [
        news,
        {...news, 'id': 'news_two'}
      ],
      [
        {...news, 'visible': false}
      ],
      [
        {
          ...news,
          'title': {'en': 'x' * 81}
        }
      ],
      [
        {
          ...news,
          'body': {'en': '\u0001'}
        }
      ],
    ]) {
      expect(() => UiRuntimeConfig.parse({...doc, 'blocks': blocks}),
          throwsFormatException);
    }
  });

  test(
      'localized text falls back without replacing native translations with blanks',
      () {
    final block = UiBlock(
        id: 'news', type: 'news', title: {'en': 'Local stories', 'ta': ''});
    expect(block.localized(block.title, 'ta', 'News'), 'Local stories');
    expect(block.localized({}, 'ta', 'செய்திகள்'), 'செய்திகள்');
  });

  test('last valid UI survives an offline launch and malformed remote release',
      () async {
    final service = UiRuntimeService(fetch: () async => row(2));
    await service.initialize(build: 15);
    expect(await service.refresh(force: true), isTrue);
    service.dispose();
    final offline =
        UiRuntimeService(fetch: () async => throw StateError('offline'));
    await offline.initialize(build: 15);
    expect(offline.current.revision, 2);
    expect(await offline.refresh(force: true), isFalse);
    expect(offline.current.revision, 2);
    offline.dispose();
    final malformed = UiRuntimeService(
        fetch: () async => {
              ...row(3),
              'document': {'schema': 999}
            });
    await malformed.initialize(build: 15);
    expect(await malformed.refresh(force: true), isFalse);
    expect(malformed.current.revision, 2);
    final saved = (await SharedPreferences.getInstance())
        .getString(UiRuntimeService.cacheKey)!;
    expect(jsonDecode(saved)['revision'], 2);
    malformed.dispose();
  });

  test('incompatible remote and cached releases use bundled defaults',
      () async {
    SharedPreferences.setMockInitialValues(
        {UiRuntimeService.cacheKey: jsonEncode(row(4, minBuild: 16))});
    final service = UiRuntimeService(fetch: () async => row(4, minBuild: 16));
    await service.initialize(build: 15);
    expect(service.current.revision, 0);
    expect(await service.refresh(force: true), isFalse);
    expect(service.current.revision, 0);
    service.dispose();
  });

  test(
      'concurrent refreshes share one fetch and old responses cannot downgrade a layout',
      () async {
    final pending = Completer<Map<String, dynamic>?>();
    var calls = 0;
    final service = UiRuntimeService(fetch: () {
      calls++;
      return pending.future;
    });
    await service.initialize(build: 15);
    final first = service.refresh(force: true);
    final second = service.refresh(force: true);
    pending.complete(row(5));
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(calls, 1);
    service.dispose();
    final stale = UiRuntimeService(fetch: () async => row(4));
    await stale.initialize(build: 15);
    expect(await stale.refresh(force: true), isFalse);
    expect(stale.current.revision, 5);
    stale.dispose();
  });

  testWidgets(
      'a newly published revision updates mounted home without restarting',
      (tester) async {
    final config = UiRuntimeConfig(blocks: [
      UiBlock(id: 'notice', type: 'notice', title: {'en': 'New live notice'}),
      UiBlock(id: 'news', type: 'news', title: {'en': 'Live headlines'}),
    ]);
    final service =
        UiRuntimeService(fetch: () async => row(10, config: config));
    await service.initialize(build: 15);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: LocaleController.supported,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: HomePage(runtimeService: service)),
    ));
    await tester.pump();
    expect(find.text('New live notice'), findsNothing);
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pump();
    expect(find.text('New live notice'), findsOneWidget);
    expect(find.text('Live headlines'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets(
      'remote order, titles, visibility and feature gates affect native home',
      (tester) async {
    FeatureFlagService.debugSetFlags({'jobs': false, 'events': false});
    final config = UiRuntimeConfig.parse({
      'schema': 1,
      'density': 'compact',
      'blocks': [
        {
          'id': 'notice',
          'type': 'notice',
          'visible': true,
          'title': {'en': 'Town update', 'ta': 'நகர அறிவிப்பு'},
          'body': {'en': 'Welcome back'}
        },
        {
          'id': 'news',
          'type': 'news',
          'visible': true,
          'title': {'en': 'Local stories'}
        },
        {'id': 'reports', 'type': 'reports', 'visible': false},
        {
          'id': 'jobs',
          'type': 'jobs',
          'visible': true,
          'title': {'en': 'Hidden jobs'}
        },
        {
          'id': 'events',
          'type': 'events',
          'visible': true,
          'title': {'en': 'Hidden events'}
        },
      ],
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: LocaleController.supported,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: HomePage(runtimeOverride: config)),
    ));
    await tester.pump();
    expect(find.text('Town update'), findsOneWidget);
    expect(find.text('Local stories'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Town update')).dy,
        lessThan(tester.getTopLeft(find.text('Local stories')).dy));
    expect(find.text('Hidden jobs'), findsNothing);
    expect(find.text('Hidden events'), findsNothing);
    expect(find.byType(Rail), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
