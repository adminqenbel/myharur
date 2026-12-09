import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:myharur/core/l10n/locale_controller.dart';
import 'package:myharur/core/models/runtime_manifest.dart';
import 'package:myharur/core/models/ui_runtime_config.dart';
import 'package:myharur/core/models/user_profile.dart';
import 'package:myharur/core/services/auth_service.dart';
import 'package:myharur/core/services/runtime_assets.dart';
import 'package:myharur/core/services/ui_runtime_service.dart';
import 'package:myharur/core/widgets/ui_runtime_scope.dart';
import 'package:myharur/features/auth/auth_page.dart';
import 'package:myharur/features/runtime/runtime_features.dart';
import 'package:myharur/features/runtime/runtime_forms.dart';
import 'package:myharur/features/admin/ui_screen_editor.dart';

Map<String, dynamic> document() =>
    jsonDecode(File('design/ui-runtime/runtime3.json').readAsStringSync());
Map<String, dynamic> page(List<dynamic> nodes,
        {String id = 'test_feature', String audience = 'public'}) =>
    {
      'id': id,
      'title': {'en': 'Test feature', 'ta': 'சேவை'},
      'icon': 'features',
      'audience': audience,
      'enabled': true,
      'nodes': nodes
    };
Map<String, dynamic> input(String id, {String type = 'number'}) => {
      'id': id,
      'type': type,
      'label': {'en': id},
      'required': true,
      'min': 0,
      'max': 1000
    };
Map<String, dynamic> metadata(List<int> bytes,
    {String kind = 'image', String extension = 'png'}) {
  final hash = sha256.convert(bytes).toString();
  return {
    'kind': kind,
    'sha256': hash,
    'path': '$hash.$extension',
    'bytes': bytes.length
  };
}

Widget app(Widget child,
        {UiRuntimeConfig? config,
        UiRuntimeService? service,
        bool preview = false}) =>
    UiRuntimeScope(
        service: service,
        configOverride: config,
        preview: preview,
        child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: LocaleController.supported,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: child));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.debugSetProfile(const UserProfile(
        id: 'u1',
        mmid: '22',
        username: '@me',
        fullName: 'Me',
        email: 'me@example.com',
        roles: ['resident'],
        onboardingState: 'COMPLETE'));
  });
  test(
      'runtime defaults and schema 3 round-trip with native compatibility gates',
      () {
    expect(RuntimeManifest.defaults.enabled, isTrue);
    final config = UiRuntimeConfig.parse(document());
    expect(config.schema, 3);
    expect(config.screen('login').verticalAlignment, 'center');
    expect(UiRuntimeConfig.parse(config.toJson()).toJson(), config.toJson());
    expect(
        () => UiRuntimeSnapshot.parse(
            {'revision': 1, 'min_build': 17, 'document': document()}, 16),
        throwsFormatException);
  });
  test(
      'rejects unbounded trees, unknown code and backend/security configuration',
      () {
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (d) => d['runtime']['javascript'] = 'alert(1)',
      (d) =>
          d['runtime']['navigation']['order'] = ['home', 'features', 'account'],
      (d) => d['runtime']['pages'] = [
            page([
              {'id': 'code', 'type': 'webview', 'value': 'https://example.com'}
            ])
          ],
      (d) => d['runtime']['pages'] = [
            page([
              {
                'id': 'submit',
                'type': 'button',
                'action': {'type': 'rpc', 'target': 'delete_user'}
              }
            ])
          ],
      (d) => d['runtime']['pages'] = [
            page([
              {
                'id': 'bad',
                'type': 'button',
                'action': {'type': 'external', 'target': 'http://example.com'}
              }
            ])
          ],
      (d) => d['runtime']['pages'] = [
            page([
              {
                'id': 'bad',
                'type': 'button',
                'action': {'type': 'page', 'target': 'missing'}
              }
            ])
          ],
      (d) => d['screens']['login']['layout']['vertical_alignment'] = 'execute',
      (d) => d['screens']['login']['layout']['max_width'] = 99999,
    ]) {
      final d = document();
      mutate(d);
      expect(() => UiRuntimeConfig.parse(d), throwsFormatException);
    }
    var node = <String, dynamic>{
      'id': 'leaf',
      'type': 'text',
      'text': {'en': 'hello'}
    };
    for (var i = 0; i < 7; i++) {
      node = {
        'id': 'parent_$i',
        'type': 'column',
        'children': [node]
      };
    }
    final d = document();
    d['runtime']['pages'] = [
      page([node])
    ];
    expect(() => UiRuntimeConfig.parse(d), throwsFormatException);
  });
  test(
      'rejects credential fields, forms in auth slots and unknown calculator inputs',
      () {
    for (final fields in [
      [input('password', type: 'text')],
      [input('same'), input('same')],
      [input('x', type: 'file_upload')],
    ]) {
      final d = document();
      d['runtime']['pages'] = [
        page([
          {'id': 'register', 'type': 'form', 'fields': fields}
        ])
      ];
      expect(() => UiRuntimeConfig.parse(d), throwsFormatException);
    }
    final d = document();
    d['runtime']['placements']['login_before'] = [
      {
        'id': 'fake_login',
        'type': 'form',
        'fields': [input('x')]
      }
    ];
    expect(() => UiRuntimeConfig.parse(d), throwsFormatException);
    final calc = document();
    calc['runtime']['pages'] = [
      page([
        {
          'id': 'calc',
          'type': 'calculator',
          'fields': [input('x')],
          'expression': {'field': 'unknown'}
        }
      ])
    ];
    expect(() => UiRuntimeConfig.parse(calc), throwsFormatException);
  });
  test('calculator is finite and bounded without evaluating executable strings',
      () {
    expect(
        RuntimeManifest.calculate({
          'op': 'multiply',
          'args': [
            {'field': 'quantity'},
            {'const': 10}
          ]
        }, {
          'quantity': 3
        }),
        30);
    expect(
        RuntimeManifest.calculate({
          'op': 'divide',
          'args': [
            {'const': 1},
            {'const': 0}
          ]
        }, {}),
        isNull);
    expect(RuntimeManifest.calculate({'field': 'x'}, {'x': double.infinity}),
        isNull);
    expect(
        RuntimeManifest.calculate({
          'op': 'power',
          'args': [
            {'const': 1000000},
            {'const': 12}
          ]
        }, {}),
        isNull);
  });
  test(
      'managed assets reject arbitrary URLs, path traversal and oversized manifests',
      () {
    final bytes = File('assets/brand/logo.png').readAsBytesSync();
    final a = metadata(bytes);
    for (final patch in [
      {'path': 'https://evil.example/a.png'},
      {'path': '../logo.png'},
      {'bytes': 9999999},
      {'sha256': 'wrong'},
    ]) {
      final d = document();
      d['runtime']['assets'] = {
        'logo': {...a, ...patch}
      };
      expect(() => UiRuntimeConfig.parse(d), throwsFormatException);
    }
  });
  testWidgets(
      'verified image download is cached and hash mismatch never activates',
      (tester) async {
    final bytes = File('assets/brand/logo.png').readAsBytesSync();
    final a = metadata(bytes);
    var requests = 0;
    final store = RuntimeAssets(useDisk: false, imageDimensions: (_) async => (640,180), client: MockClient((r) async {
      requests++;
      expect(r.url.path, contains('/ui-runtime-assets/'));
      expect(r.followRedirects, isFalse);
      return http.Response.bytes(bytes, 200);
    }));
    final m = RuntimeManifest.defaults.toJson();
    m['assets'] = {'logo': a};
    m['branding']['logo'] = 'logo';
    await tester.runAsync(() => store.warm(RuntimeManifest.parse(m)));
    expect(store.bytesFor(a), isNotNull);
    expect(store.ratioFor(a), greaterThan(0));
    await tester.runAsync(() => store.warm(RuntimeManifest.parse(m)));
    expect(requests, 1);
    final bad = {...a, 'sha256': 'a' * 64, 'path': '${'a' * 64}.png'};
    m['assets'] = {'logo': bad};
    await tester.runAsync(() => store.warm(RuntimeManifest.parse(m)));
    expect(store.bytesFor(bad), isNull);
    store.dispose();
  });
  testWidgets(
      'published vertical positioning moves login and preserves entered values',
      (tester) async {
    var d = document();
    d['screens']['login']['layout']['vertical_alignment'] = 'start';
    var revision = 1;
    final service = UiRuntimeService(
        fetch: () async =>
            {'revision': revision, 'min_build': 17, 'document': d});
    await service.initialize(build: 17);
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pumpWidget(app(AuthPage(onGuest: () {}), service: service));
    await tester.pumpAndSettle();
    final old = tester.getTopLeft(find.text('Continue with Google')).dy;
    d['screens']['login']['layout']['vertical_alignment'] = 'center';
    revision++;
    // A tall viewport makes the centering difference measurable.
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Continue with Google')).dy,
        greaterThan(old + 100));
    await tester.tap(find.text('Other sign-in methods'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'my_username');
    d['screens']['login']['layout']['vertical_alignment'] = 'end';
    revision++;
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'my_username');
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });
  testWidgets(
      'a new feature page appears through live configuration, without rebuilding the app',
      (tester) async {
    final d = document();
    var revision = 1;
    final service = UiRuntimeService(
        fetch: () async =>
            {'revision': revision, 'min_build': 17, 'document': d});
    await service.initialize(build: 17);
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pumpWidget(app(const RuntimeFeaturesPage(), service: service));
    await tester.pumpAndSettle();
    expect(find.text('Community desk'), findsNothing);
    d['runtime']['pages'] = [
      {
        ...page([
          {
            'id': 'welcome',
            'type': 'text',
            'text': {'en': 'New native feature'}
          }
        ]),
        'title': {'en': 'Community desk'}
      }
    ];
    revision++;
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pumpAndSettle();
    expect(find.text('Community desk'), findsOneWidget);
    await tester.tap(find.text('Community desk'));
    await tester.pumpAndSettle();
    expect(find.text('New native feature'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });
  testWidgets(
      'runtime form drafts survive reparenting, validation prevents empty submission',
      (tester) async {
    final node = {
      'id': 'register',
      'type': 'form',
      'text': {'en': 'Register interest'},
      'fields': [input('name', type: 'text')]
    };
    final d = document();
    d['runtime']['pages'] = [
      page([node])
    ];
    final cfg = UiRuntimeConfig.parse(d);
    await tester.pumpWidget(
        app(const RuntimeFeaturePage(pageId: 'test_feature'), config: cfg));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pump();
    expect(find.text('Required'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Alice');
    // Change tree parent while keeping page/form identities. Drafts are account-scoped.
    d['runtime']['pages'][0]['nodes'] = [
      {
        'id': 'wrapper',
        'type': 'card',
        'children': [node]
      }
    ];
    await tester.pumpWidget(app(
        const RuntimeFeaturePage(pageId: 'test_feature'),
        config: UiRuntimeConfig.parse(d)));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'calculator components update locally and read-only previews cannot submit',
      (tester) async {
    final node = {
      'id': 'calc',
      'type': 'calculator',
      'fields': [input('quantity')],
      'expression': {
        'op': 'multiply',
        'args': [
          {'field': 'quantity'},
          {'const': 10}
        ]
      }
    };
    final d = document();
    d['runtime']['pages'] = [
      page([node])
    ];
    await tester.pumpWidget(app(
        const RuntimeFeaturePage(pageId: 'test_feature'),
        config: UiRuntimeConfig.parse(d)));
    await tester.enterText(find.byType(TextFormField), '3');
    await tester.pump();
    expect(find.text('30.00'), findsOneWidget);
    d['runtime']['pages'][0]['nodes'] = [
      {
        'id': 'registration',
        'type': 'form',
        'fields': [input('name', type: 'text')]
      }
    ];
    await tester.pumpWidget(app(
        const RuntimeFeaturePage(pageId: 'test_feature'),
        config: UiRuntimeConfig.parse(d),
        preview: true));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
        isNot(false));
    final form = tester.widget<RuntimeForm>(find.byType(RuntimeForm));
    expect(form.pageId, 'test_feature');
    await tester.tap(find.text('Submit'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Required'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'visual editor accepts layout changes and saving copy for schema 3',
      (tester) async {
    var config = UiRuntimeConfig.parse(document()).screen('login');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: StatefulBuilder(
                    builder: (ctx, update) => UiScreenEditor(
                        config: config,
                        onChanged: (v) => update(() => config = v)))))));
    expect(find.text('Vertical content alignment'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('signin subtitle'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('signin subtitle'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Edited intro');
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(config.copy['signin_subtitle']?['en'], 'Edited intro');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
