import 'package:flutter/material.dart';

import '../../core/models/alert.dart';
import '../../core/models/weather.dart';
import '../map/location_services.dart';
import '../news/news_page.dart';
import '../reports/alert_widgets.dart';
import '../weather/inline_weather.dart';
import '../weather/weather_page.dart';
import 'local_activity.dart';
import 'local_data.dart';
import 'local_directory.dart';
import 'local_inbox.dart';

class LocalHome extends StatelessWidget {
  const LocalHome({super.key, this.onNews, this.onSignIn});
  final VoidCallback? onNews;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tiles = [
      (
        lt(context, 'News', 'செய்திகள்'),
        Icons.newspaper_outlined,
        onNews ??
            () => localOpen(context,
                Scaffold(body: NewsPage(headlinesOnly: onSignIn != null)))
      ),
      (
        activityTitle(context, true),
        Icons.work_outline,
        () => localOpen(
            context, LocalActivityPage(jobs: true, onSignIn: onSignIn))
      ),
      (
        LocalDirectory.hospital.title(context),
        Icons.local_hospital_outlined,
        () => _directory(context, LocalDirectory.hospital)
      ),
      (
        LocalDirectory.shops.title(context),
        Icons.storefront_outlined,
        () => _directory(context, LocalDirectory.shops)
      ),
      (
        LocalDirectory.transport.title(context),
        Icons.directions_bus_outlined,
        () => _directory(context, LocalDirectory.transport)
      ),
      (
        LocalDirectory.education.title(context),
        Icons.school_outlined,
        () => _directory(context, LocalDirectory.education)
      ),
      (
        activityTitle(context, false),
        Icons.event_outlined,
        () => localOpen(
            context, LocalActivityPage(jobs: false, onSignIn: onSignIn))
      ),
      (
        LocalDirectory.schemes.title(context),
        Icons.account_balance_outlined,
        () => _directory(context, LocalDirectory.schemes)
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LocalConditions(showInbox: onSignIn == null),
          OutlinedButton.icon(
            onPressed: () =>
                localOpen(context, _LocalSearchPage(onSignIn: onSignIn)),
            icon: const Icon(Icons.search),
            label: Text(lt(
                context, 'Search around Harur', 'அரூரைச் சுற்றித் தேடுங்கள்')),
            style: OutlinedButton.styleFrom(
                alignment: AlignmentDirectional.centerStart),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14);
            final columns = constraints.maxWidth < 355 || scale > 18 ? 2 : 4;
            final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (label, icon, open) in tiles)
                SizedBox(
                  width: width,
                  child: Material(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: open,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 10, horizontal: 3),
                        child: Column(children: [
                          Icon(icon, size: 22),
                          const SizedBox(height: 5),
                          Text(label,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelMedium),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]);
          }),
        ],
      ),
    );
  }

  void _directory(BuildContext context, LocalDirectory directory) =>
      localOpen(context, LocalDirectoryPage(directory, onSignIn: onSignIn));
}

class LocalConditions extends StatelessWidget {
  const LocalConditions({super.key, this.showInbox = false});

  final bool showInbox;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: LocalTown.selected,
        builder: (context, town, _) => Row(
          children: [
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.location_on_outlined, size: 16),
                    label: Text(LocalTown.name(context, town)),
                    onPressed: () => _chooseTown(context),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      textStyle: Theme.of(context).textTheme.labelMedium?.copyWith(fontSize: 13),
                    ),
                  ),
                  InlineWeather(
                    location: town,
                    onTap: () => openLocalWeather(context),
                  ),
                ],
              ),
            ),
            if (showInbox)
              IconButton(
                tooltip:
                    lt(context, 'Notification inbox', 'அறிவிப்புப் பெட்டி'),
                onPressed: () => localOpen(context, const LocalInboxPage()),
                icon: const Icon(Icons.notifications_outlined),
              ),
          ],
        ),
      );

  Future<void> _chooseTown(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
          child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.my_location),
            title: Text(lt(context, 'Use my location once',
                'என் இருப்பிடத்தை ஒருமுறை பயன்படுத்தவும்')),
            onTap: () => Navigator.pop(context, 'device'),
          ),
          for (final town in WeatherLocation.all)
            ListTile(
              title: Text(LocalTown.name(context, town)),
              onTap: () => Navigator.pop(context, town.id),
            ),
        ],
      )),
    );
    if (choice == null || !context.mounted) return;
    if (choice != 'device') {
      await LocalTown.select(
          WeatherLocation.all.firstWhere((town) => town.id == choice));
      return;
    }
    final result = await DeviceLocation.current();
    if (!context.mounted) return;
    final position = result.position;
    if (position == null) {
      localMessage(
          context,
          lt(context, 'Location unavailable. Choose Harur or Dharmapuri.',
              'இருப்பிடம் கிடைக்கவில்லை. அரூர் அல்லது தருமபுரியைத் தேர்ந்தெடுக்கவும்.'));
      return;
    }
    double distance(WeatherLocation town) {
      final dLat = town.lat - position.latitude;
      final dLon = town.lon - position.longitude;
      return dLat * dLat + dLon * dLon;
    }

    await LocalTown.select(
        distance(WeatherLocation.harur) <= distance(WeatherLocation.dharmapuri)
            ? WeatherLocation.harur
            : WeatherLocation.dharmapuri);
  }
}

Future<void> openLocalWeather(BuildContext context) => localOpen(
      context,
      const Scaffold(body: WeatherPage(showBack: true)),
    );

class _LocalSearchPage extends StatefulWidget {
  const _LocalSearchPage({this.onSignIn});
  final VoidCallback? onSignIn;

  @override
  State<_LocalSearchPage> createState() => _LocalSearchPageState();
}

class _LocalSearchPageState extends State<_LocalSearchPage> {
  final controller = TextEditingController();
  String term = '';

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void search() => setState(() => term = controller.text.trim());

  Future<List<LocalRow>> load() async {
    if (term.length < 2) return [];
    final pattern = '%${term.replaceAll(RegExp(r'[\\%_*]'), ' ')}%';
    final db = LocalData.db;
    final results = await Future.wait([
      db
          .from('news_articles')
          .select('title,url')
          .ilike('title', pattern)
          .order('published_at', ascending: false)
          .limit(12),
      db
          .from('alerts')
          .select()
          .eq('status', 'published')
          .inFilter('kind', ['job', 'event', 'news', 'report'])
          .isFilter('deleted_at', null)
          .or('expires_at.is.null,expires_at.gt.${DateTime.now().toUtc().toIso8601String()}')
          .ilike('title', pattern)
          .limit(15),
      db
          .from('local_places')
          .select('kind,title,town,source_url')
          .ilike('title', pattern)
          .limit(12),
    ]);
    return [
      for (final row in results[0]) {...row, 'type': 'article'},
      for (final row in results[1]) {...row, 'type': 'alert'},
      for (final row in results[2]) {...row, 'type': 'directory'},
    ];
  }

  @override
  Widget build(BuildContext context) => LocalList<LocalRow>(
        key: ValueKey(term),
        title: lt(context, 'Search', 'தேடல்'),
        load: load,
        header: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: controller,
            maxLength: 80,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search(),
            decoration: InputDecoration(
              labelText:
                  lt(context, 'Name or headline', 'பெயர் அல்லது தலைப்பு'),
              suffixIcon:
                  IconButton(icon: const Icon(Icons.search), onPressed: search),
            ),
          ),
        ),
        item: (context, row, _) => ListTile(
          title: Text(field(row, 'title')),
          subtitle:
              row['type'] == 'directory' ? Text(field(row, 'town')) : null,
          onTap: () {
            if (row['type'] == 'article' || row['type'] == 'directory') {
              localLink(context,
                  field(row, row['type'] == 'article' ? 'url' : 'source_url'));
              return;
            }
            final alert = Alert.fromJson(row);
            if (alert.isJob || alert.isEvent) {
              localOpen(context,
                  LocalActivityDetail(alert, onSignIn: widget.onSignIn));
            } else {
              showAlertDetail(context, alert);
            }
          },
        ),
      );
}
