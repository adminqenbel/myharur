import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/weather.dart';
import '../../core/services/supabase_config.dart';
import '../../core/util/safe_launch.dart';

typedef LocalRow = Map<String, dynamic>;

String lt(BuildContext context, String english, String tamil) =>
    Localizations.localeOf(context).languageCode == 'ta' ? tamil : english;

String field(LocalRow row, String key) => row[key]?.toString() ?? '';

class LocalData {
  static SupabaseClient get db => SupabaseConfig.client!;
  static String? get user => SupabaseConfig.client?.auth.currentUser?.id;

  static Future<void> change(String name, Map<String, Object?> params) async {
    await db.rpc(name, params: params);
  }
}

class LocalTown {
  static final selected = ValueNotifier(WeatherLocation.harur);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('local_weather_town') ==
          WeatherLocation.dharmapuri.id) {
        selected.value = WeatherLocation.dharmapuri;
      }
    } catch (_) {
      // Keep the default town if local storage is unavailable.
    }
  }

  static Future<void> select(WeatherLocation town) async {
    selected.value = town;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('local_weather_town', town.id);
    } catch (_) {
      // The town still applies to the current session.
    }
  }

  static String name(BuildContext context, WeatherLocation town) =>
      town == WeatherLocation.harur
          ? lt(context, 'Harur', 'அரூர்')
          : lt(context, 'Dharmapuri', 'தருமபுரி');
}

void localMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> localLink(BuildContext context, String link) async {
  if (!await safeLaunch(link) && context.mounted) {
    localMessage(
        context,
        lt(context, 'Could not open this link.',
            'இணைப்பைத் திறக்க முடியவில்லை.'));
  }
}

Future<void> localRun(BuildContext context, Future<void> Function() action,
    {VoidCallback? onDone}) async {
  try {
    await action();
    if (context.mounted) onDone?.call();
  } on PostgrestException catch (error) {
    if (!context.mounted) return;
    final message = switch (error.message) {
      'verified_contact_required' => lt(
          context,
          'Verify an email address or phone number first.',
          'முதலில் மின்னஞ்சல் அல்லது தொலைபேசி எண்ணைச் சரிபார்க்கவும்.'),
      'job_closed' => lt(context, 'Applications are closed for this job.',
          'இந்த வேலைக்கு விண்ணப்பங்கள் மூடப்பட்டுள்ளன.'),
      'event_closed' => lt(context, 'Registration is closed for this event.',
          'இந்த நிகழ்விற்கான பதிவு மூடப்பட்டுள்ளது.'),
      _ when error.code == '23505' => lt(context, 'You already submitted this.',
          'இதை ஏற்கனவே சமர்ப்பித்துள்ளீர்கள்.'),
      _ => lt(context, 'Could not save this change.',
          'மாற்றத்தைச் சேமிக்க முடியவில்லை.'),
    };
    localMessage(context, message);
  } catch (_) {
    if (context.mounted) {
      localMessage(
          context,
          lt(context, 'Could not connect. Try again.',
              'இணைக்க முடியவில்லை. மீண்டும் முயற்சிக்கவும்.'));
    }
  }
}

Future<void> localOpen(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

class LocalList<T> extends StatefulWidget {
  const LocalList({
    super.key,
    required this.title,
    required this.load,
    required this.item,
    this.actions = const [],
    this.header,
    this.bottom,
  });

  final String title;
  final Future<List<T>> Function() load;
  final Widget Function(BuildContext, T, VoidCallback refresh) item;
  final List<Widget> actions;
  final Widget? header;
  final Widget? bottom;

  @override
  State<LocalList<T>> createState() => _LocalListState<T>();
}

class _LocalListState<T> extends State<LocalList<T>> {
  late Future<List<T>> rows = Future.sync(widget.load);

  Future<void> refresh() async {
    setState(() => rows = Future.sync(widget.load));
    try {
      await rows;
    } catch (_) {
      // The list displays the retry state.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title), actions: widget.actions),
        bottomNavigationBar: widget.bottom == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: widget.bottom,
                ),
              ),
        body: FutureBuilder<List<T>>(
          future: rows,
          builder: (context, snapshot) {
            final items = snapshot.data ?? <T>[];
            return RefreshIndicator(
              onRefresh: refresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (widget.header != null)
                    SliverToBoxAdapter(child: widget.header!),
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData)
                    const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: CircularProgressIndicator()))
                  else if (snapshot.hasError)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: TextButton(
                          onPressed: refresh,
                          child: Text(lt(context, 'Could not load. Retry',
                              'ஏற்ற முடியவில்லை. மீண்டும் முயற்சிக்கவும்')),
                        ),
                      ),
                    )
                  else if (items.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                          child: Text(lt(context, 'Nothing to show yet',
                              'இன்னும் பதிவுகள் இல்லை'))),
                    )
                  else
                    SliverList.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) =>
                          widget.item(context, items[index], refresh),
                    ),
                ],
              ),
            );
          },
        ),
      );
}

Widget localCard(Widget child) => Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
