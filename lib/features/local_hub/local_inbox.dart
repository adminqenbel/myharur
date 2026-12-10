import 'package:flutter/material.dart';

import '../../core/models/alert.dart';
import '../../core/models/weather.dart';
import '../weather/weather_page.dart';
import 'local_activity.dart';
import 'local_data.dart';

class LocalInboxPage extends StatelessWidget {
  const LocalInboxPage({super.key});

  @override
  Widget build(BuildContext context) => LocalList<LocalRow>(
        title: lt(context, 'Notification inbox', 'அறிவிப்புப் பெட்டி'),
        actions: [
          IconButton(
            tooltip: lt(context, 'Local notification settings',
                'உள்ளூர் அறிவிப்பு அமைப்புகள்'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () =>
                localOpen(context, const _LocalNotificationPreferences()),
          ),
        ],
        load: () => LocalData.db
            .from('local_notification_inbox')
            .select(
                'id,kind,item_id,title,title_ta,body,body_ta,read_at,created_at')
            .order('created_at', ascending: false)
            .limit(80),
        item: (context, row, refresh) => ListTile(
          leading: Icon(row['read_at'] == null
              ? Icons.notifications_active_outlined
              : Icons.notifications_none),
          title: Text(lt(context, field(row, 'title'), field(row, 'title_ta'))),
          subtitle:
              Text(lt(context, field(row, 'body'), field(row, 'body_ta'))),
          onTap: () async {
            await openLocalNotification(context, field(row, 'id'));
            refresh();
          },
        ),
      );
}

Future<void> openLocalNotification(BuildContext context, String id) async {
  if (LocalData.user == null) return;
  try {
    final row = await LocalData.db
        .from('local_notification_inbox')
        .select('kind,item_id,town,read_at')
        .eq('id', id)
        .maybeSingle();
    if (!context.mounted) return;
    if (row == null) {
      localMessage(
          context,
          lt(context, 'This notification is no longer available.',
              'இந்த அறிவிப்பு தற்போது கிடைக்கவில்லை.'));
      return;
    }
    if (row['read_at'] == null) {
      await LocalData.db.from('local_notification_inbox').update({
        'read_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id);
    }
    final itemId = row['item_id'] as String?;
    final kind = row['kind'];
    if (!context.mounted) return;
    if (kind == 'weather') {
      await localOpen(
          context,
          Scaffold(
              body: WeatherPage(
            showBack: true,
            initialLocation: row['town'] == 'dharmapuri'
                ? WeatherLocation.dharmapuri
                : WeatherLocation.harur,
          )));
      return;
    }
    if (kind == 'news' && itemId != null) {
      final article = await LocalData.db
          .from('news_articles')
          .select('url')
          .eq('id', itemId)
          .maybeSingle();
      if (context.mounted && article != null) {
        await localLink(context, field(article, 'url'));
        return;
      }
    }
    if ((kind == 'job' || kind == 'event' || kind == 'events') &&
        itemId != null) {
      final alert = await LocalData.db
          .from('alerts')
          .select()
          .eq('id', itemId)
          .inFilter('kind', ['job', 'event'])
          .isFilter('deleted_at', null)
          .maybeSingle();
      if (context.mounted && alert != null) {
        await localOpen(context, LocalActivityDetail(Alert.fromJson(alert)));
        return;
      }
    }
    if (!context.mounted) return;
    if (kind == 'job' || kind == 'event' || kind == 'events') {
      await localOpen(context, LocalMyActivityPage(jobs: kind == 'job'));
    } else {
      localMessage(
          context,
          lt(context, 'This notification is no longer available.',
              'இந்த அறிவிப்பு தற்போது கிடைக்கவில்லை.'));
    }
  } catch (_) {
    if (context.mounted) {
      localMessage(
          context,
          lt(context, 'Could not open this notification.',
              'இந்த அறிவிப்பைத் திறக்க முடியவில்லை.'));
    }
  }
}

class _LocalNotificationPreferences extends StatefulWidget {
  const _LocalNotificationPreferences();

  @override
  State<_LocalNotificationPreferences> createState() =>
      _LocalNotificationPreferencesState();
}

class _LocalNotificationPreferencesState
    extends State<_LocalNotificationPreferences> {
  late Future<LocalRow> prefs = load();
  bool saving = false;

  Future<LocalRow> load() async {
    final rows = await LocalData.db.rpc('my_local_notification_prefs') as List;
    return rows.isEmpty ? {} : Map<String, dynamic>.from(rows.first as Map);
  }

  Future<void> save(LocalRow values, String key, Object value) async {
    setState(() => saving = true);
    final next = {...values, key: value};
    await localRun(
        context,
        () => LocalData.change('set_local_notification_prefs', {
              'p_personal': next['local_personal'] ?? true,
              'p_news': next['local_news'] ?? false,
              'p_daily': next['local_daily'] ?? false,
              'p_town': next['local_town'] ?? 'harur',
            }),
        onDone: () => setState(() => prefs = Future.value(next)));
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(
                lt(context, 'Local notifications', 'உள்ளூர் அறிவிப்புகள்'))),
        body: FutureBuilder(
          future: prefs,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                  child: TextButton(
                onPressed: () => setState(() => prefs = load()),
                child: Text(lt(context, 'Could not load. Retry',
                    'ஏற்ற முடியவில்லை. மீண்டும் முயலவும்')),
              ));
            }
            final values = snapshot.data;
            if (values == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(children: [
              SwitchListTile(
                title: Text(lt(context, 'Job and event push',
                    'வேலை மற்றும் நிகழ்வு அறிவிப்புகள்')),
                value: values['local_personal'] != false,
                onChanged: saving
                    ? null
                    : (value) => save(values, 'local_personal', value),
              ),
              SwitchListTile(
                title: Text(lt(context, 'Occasional local news',
                    'அவ்வப்போது உள்ளூர் செய்திகள்')),
                value: values['local_news'] == true,
                onChanged: saving
                    ? null
                    : (value) => save(values, 'local_news', value),
              ),
              SwitchListTile(
                title: Text(lt(context, 'Twice-daily local updates',
                    'நாளுக்கு இருமுறை உள்ளூர் தகவல்கள்')),
                subtitle: Text(lt(
                    context,
                    'Local weather or upcoming events at 8:00 am and 6:30 pm IST.',
                    'காலை 8:00 மற்றும் மாலை 6:30 IST மணிக்கு உள்ளூர் வானிலை அல்லது நிகழ்வுகள்.')),
                value: values['local_daily'] == true,
                onChanged: saving
                    ? null
                    : (value) => save(values, 'local_daily', value),
              ),
              ListTile(
                title: Text(
                    lt(context, 'Town for updates', 'தகவல்களுக்கான நகரம்')),
                trailing: DropdownButton<String>(
                  value: values['local_town'] as String? ?? 'harur',
                  onChanged: saving
                      ? null
                      : (value) {
                          if (value != null) save(values, 'local_town', value);
                        },
                  items: [
                    for (final town in WeatherLocation.all)
                      DropdownMenuItem(
                          value: town.id,
                          child: Text(LocalTown.name(context, town))),
                  ],
                ),
              ),
            ]);
          },
        ),
      );
}
