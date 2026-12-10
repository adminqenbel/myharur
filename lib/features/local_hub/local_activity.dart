import 'package:flutter/material.dart';

import '../../core/models/alert.dart';
import '../../core/services/alerts_service.dart';
import '../alerts/submit_alert_page.dart';
import '../reports/alert_widgets.dart';
import 'local_data.dart';

String activityTitle(BuildContext context, bool jobs) => jobs
    ? lt(context, 'Jobs', 'வேலைவாய்ப்புகள்')
    : lt(context, 'Events', 'நிகழ்வுகள்');

class LocalActivityPage extends StatelessWidget {
  const LocalActivityPage({super.key, required this.jobs, this.onSignIn});
  final bool jobs;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final signedIn = LocalData.user != null;
    return LocalList<Alert>(
      title: activityTitle(context, jobs),
      load: () async =>
          await AlertsService.fetchFeedAlerts(
              kind: jobs ? 'job' : 'event', limit: 60) ??
          (throw StateError('Activity feed unavailable')),
      actions: [
        if (signedIn)
          IconButton(
            tooltip: jobs
                ? lt(context, 'My applications', 'என் விண்ணப்பங்கள்')
                : lt(context, 'My events', 'என் நிகழ்வுகள்'),
            onPressed: () =>
                localOpen(context, LocalMyActivityPage(jobs: jobs)),
            icon: const Icon(Icons.bookmark_outline),
          ),
      ],
      bottom: FilledButton.icon(
        icon: Icon(jobs ? Icons.work_outline : Icons.event_available),
        label: Text(!signedIn
            ? lt(context, 'Sign in to participate', 'பங்கேற்க உள்நுழையவும்')
            : jobs
                ? lt(context, 'Recruitment', 'பணியாளர் ஆட்சேர்ப்பு')
                : lt(context, 'Submit an event', 'நிகழ்வைச் சமர்ப்பிக்கவும்')),
        onPressed: !signedIn
            ? onSignIn
            : () => localOpen(
                context,
                jobs
                    ? const LocalRecruitmentPage()
                    : const SubmitAlertPage(kind: 'event')),
      ),
      item: (context, alert, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: AlertCard(
            alert: alert,
            onTap: () => localOpen(
                context, LocalActivityDetail(alert, onSignIn: onSignIn))),
      ),
    );
  }
}

class LocalActivityDetail extends StatefulWidget {
  const LocalActivityDetail(this.alert, {super.key, this.onSignIn});
  final Alert alert;
  final VoidCallback? onSignIn;

  @override
  State<LocalActivityDetail> createState() => _LocalActivityDetailState();
}

class _LocalActivityDetailState extends State<LocalActivityDetail> {
  Alert get item => widget.alert;
  bool get host =>
      LocalData.user != null && LocalData.user == item.createdByUid;
  bool busy = false;
  late Future<LocalRow?> participation = _loadParticipation();

  Future<LocalRow?> _loadParticipation() async {
    final user = LocalData.user;
    if (user == null || host) return null;
    return item.isJob
        ? await LocalData.db
            .from('local_applications')
            .select('id,status')
            .eq('job_id', item.id)
            .eq('applicant_id', user)
            .maybeSingle()
        : await LocalData.db
            .from('local_registrations')
            .select('event_id')
            .eq('event_id', item.id)
            .eq('attendee_id', user)
            .maybeSingle();
  }

  Future<void> _change(Future<void> Function() action) async {
    setState(() => busy = true);
    await localRun(context, action,
        onDone: () => setState(() => participation = _loadParticipation()));
    if (mounted) setState(() => busy = false);
  }

  Future<void> _apply() async {
    await _change(() async {
      final rows = await LocalData.db.rpc('my_local_contact') as List;
      if (!mounted) return;
      final row = rows.isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(rows.first as Map);
      if (row['email'] == null && row['phone'] == null) {
        localMessage(
            context,
            lt(context, 'Verify a contact method before applying.',
                'விண்ணப்பிக்கும் முன் தொடர்பு முறையைச் சரிபார்க்கவும்.'));
        return;
      }
      final data = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _ApplyDialog(row),
      );
      if (data == null || !mounted) return;
      await LocalData.change('local_apply', {'p_job': item.id, ...data});
      if (mounted) {
        localMessage(
            context,
            lt(context, 'Application submitted',
                'விண்ணப்பம் சமர்ப்பிக்கப்பட்டது'));
      }
    });
  }

  Future<void> _calendar() async {
    final start = item.startsAt;
    if (start == null) return;
    String stamp(DateTime date) =>
        "${date.toUtc().toIso8601String().split('.').first.replaceAll(RegExp('[-:]'), '')}Z";
    final end = item.endsAt ?? start.add(const Duration(hours: 1));
    String day(DateTime date) => date
        .toUtc()
        .add(const Duration(hours: 5, minutes: 30))
        .toIso8601String()
        .substring(0, 10)
        .replaceAll('-', '');
    final dates = item.allDay
        ? '${day(start)}/${day(item.endsAt ?? start.add(const Duration(days: 1)))}'
        : '${stamp(start)}/${stamp(end)}';
    await localLink(
        context,
        Uri.https('calendar.google.com', '/calendar/render', {
          'action': 'TEMPLATE',
          'text': item.title,
          'dates': dates,
          if (item.location != null) 'location': item.location!.text,
        }).toString());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(activityTitle(context, item.isJob))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          AlertCard(alert: item, onTap: () => showAlertDetail(context, item)),
          const SizedBox(height: 12),
          SelectableText(item.body),
          if (!item.isJob && item.startsAt != null)
            TextButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              onPressed: _calendar,
              label: Text(
                  lt(context, 'Add to calendar', 'நாட்காட்டியில் சேர்க்கவும்')),
            ),
          if (host)
            FilledButton(
              onPressed: () => localOpen(context,
                  item.isJob ? _ApplicantsPage(item) : _AttendeesPage(item)),
              child: Text(item.isJob
                  ? lt(context, 'View applicants', 'விண்ணப்பதாரர்கள்')
                  : lt(context, 'View attendees', 'பங்கேற்பாளர்கள்')),
            )
          else if (LocalData.user == null)
            FilledButton(
              onPressed: widget.onSignIn,
              child: Text(lt(
                  context, 'Sign in to participate', 'பங்கேற்க உள்நுழையவும்')),
            )
          else
            FutureBuilder<LocalRow?>(
              future: participation,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done || busy) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: () =>
                        setState(() => participation = _loadParticipation()),
                    child: Text(lt(context, 'Retry', 'மீண்டும் முயலவும்')),
                  );
                }
                final row = snapshot.data;
                if (item.isJob && row != null) {
                  return Text(
                      '${lt(context, 'Application', 'விண்ணப்பம்')} · ${_status(context, field(row, 'status'))}');
                }
                final open = item.isPublished &&
                    !item.isExpired &&
                    (item.endsAt ??
                            (!item.isJob ? item.startsAt : null) ??
                            DateTime(9999))
                        .isAfter(DateTime.now());
                if (!open && row == null) {
                  return Text(lt(context, 'Closed', 'மூடப்பட்டது'));
                }
                return FilledButton(
                  onPressed: item.isJob
                      ? _apply
                      : () => _change(() => LocalData.change(
                          'local_register_event',
                          {'p_event': item.id, 'p_join': row == null})),
                  child: Text(item.isJob
                      ? lt(context, 'Apply', 'விண்ணப்பிக்கவும்')
                      : row == null
                          ? lt(context, 'Register', 'பதிவு செய்யவும்')
                          : lt(context, 'Cancel registration',
                              'பதிவை ரத்துசெய்யவும்')),
                );
              },
            ),
        ]),
      );
}

class _ApplyDialog extends StatefulWidget {
  const _ApplyDialog(this.contact);
  final LocalRow contact;

  @override
  State<_ApplyDialog> createState() => _ApplyDialogState();
}

class _ApplyDialogState extends State<_ApplyDialog> {
  final note = TextEditingController();
  bool email = false, phone = false;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(lt(
            context, 'Apply for this job', 'இந்த வேலைக்கு விண்ணப்பிக்கவும்')),
        content: SingleChildScrollView(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(lt(context, 'Choose what to share with the recruiter.',
                'ஆட்சேர்ப்பாளருடன் எதைப் பகிர வேண்டும் என்பதைத் தேர்ந்தெடுக்கவும்.')),
            if (widget.contact['email'] != null)
              CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(field(widget.contact, 'email')),
                  value: email,
                  onChanged: (v) => setState(() => email = v!)),
            if (widget.contact['phone'] != null)
              CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(field(widget.contact, 'phone')),
                  value: phone,
                  onChanged: (v) => setState(() => phone = v!)),
            TextField(
                controller: note,
                maxLength: 1000,
                maxLines: 3,
                decoration: InputDecoration(
                    labelText: lt(
                        context, 'Note (optional)', 'குறிப்பு (விருப்பம்)'))),
          ],
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(lt(context, 'Cancel', 'ரத்துசெய்'))),
          FilledButton(
            onPressed: email || phone
                ? () => Navigator.pop(context, {
                      'p_share_email': email,
                      'p_share_phone': phone,
                      'p_note': note.text
                    })
                : null,
            child: Text(
                lt(context, 'Send application', 'விண்ணப்பத்தை அனுப்பவும்')),
          ),
        ],
      );
}

String _status(BuildContext context, String status) => switch (status) {
      'submitted' => lt(context, 'Submitted', 'சமர்ப்பிக்கப்பட்டது'),
      'reviewed' => lt(context, 'Reviewed', 'மதிப்பாய்வு செய்யப்பட்டது'),
      'contacted' => lt(context, 'Contacted', 'தொடர்பு கொள்ளப்பட்டது'),
      'withdrawn' => lt(context, 'Withdrawn', 'திரும்பப் பெறப்பட்டது'),
      _ => status,
    };

class LocalMyActivityPage extends StatelessWidget {
  const LocalMyActivityPage({super.key, required this.jobs});
  final bool jobs;

  Future<void> _openEvent(BuildContext context, String id) async {
    await localRun(context, () async {
      final event = await LocalData.db
          .from('alerts')
          .select()
          .eq('id', id)
          .eq('kind', 'event')
          .maybeSingle();
      if (!context.mounted) return;
      if (event == null) {
        localMessage(
            context,
            lt(context, 'This event is no longer public.',
                'இந்த நிகழ்வு இப்போது பொதுவில் இல்லை.'));
        return;
      }
      await localOpen(context, LocalActivityDetail(Alert.fromJson(event)));
    });
  }

  @override
  Widget build(BuildContext context) => LocalList<LocalRow>(
        title: jobs
            ? lt(context, 'My applications', 'என் விண்ணப்பங்கள்')
            : lt(context, 'My events', 'என் நிகழ்வுகள்'),
        actions: [
          if (!jobs)
            IconButton(
              icon: const Icon(Icons.event_note_outlined),
              tooltip: lt(context, 'Events I host', 'நான் நடத்தும் நிகழ்வுகள்'),
              onPressed: () => localOpen(
                  context,
                  LocalList<Alert>(
                    title: lt(
                        context, 'Events I host', 'நான் நடத்தும் நிகழ்வுகள்'),
                    load: () async => (await AlertsService.fetchMine() ??
                            (throw StateError('Hosted events unavailable')))
                        .where((alert) => alert.isEvent)
                        .toList(),
                    item: (context, event, _) => ListTile(
                      title: Text(event.title),
                      subtitle: Text(event.status),
                      onTap: () =>
                          localOpen(context, LocalActivityDetail(event)),
                    ),
                  )),
            ),
        ],
        load: () => LocalData.db
            .from(jobs ? 'local_applications' : 'local_registrations')
            .select(jobs
                ? 'id,job_id,status,created_at,alerts(title)'
                : 'event_id,created_at,alerts(title)')
            .eq(jobs ? 'applicant_id' : 'attendee_id', LocalData.user!)
            .order('created_at')
            .limit(80),
        item: (context, row, refresh) {
          final title = (row['alerts'] as Map?)?['title'] as String? ??
              lt(context, 'Listing no longer available',
                  'இந்தப் பதிவு தற்போது கிடைக்கவில்லை');
          final withdrawn = row['status'] == 'withdrawn';
          return ListTile(
            title: Text(title),
            onTap: jobs || row['alerts'] == null
                ? null
                : () async {
                    await _openEvent(context, field(row, 'event_id'));
                    refresh();
                  },
            subtitle:
                jobs ? Text(_status(context, field(row, 'status'))) : null,
            trailing: withdrawn
                ? null
                : TextButton(
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                                content: Text(jobs
                                    ? lt(context, 'Withdraw your application?',
                                        'உங்கள் விண்ணப்பத்தைத் திரும்பப் பெறவா?')
                                    : lt(context, 'Cancel your registration?',
                                        'உங்கள் பதிவை ரத்துசெய்யவா?')),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: Text(
                                          lt(context, 'Keep', 'வைத்திரு'))),
                                  FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(context, true),
                                      child: Text(
                                          lt(context, 'Confirm', 'உறுதிசெய்'))),
                                ],
                              ));
                      if (confirmed != true || !context.mounted) return;
                      await localRun(
                          context,
                          () => jobs
                              ? LocalData.change('local_application_status',
                                  {'p_id': row['id'], 'p_status': 'withdrawn'})
                              : LocalData.change('local_register_event', {
                                  'p_event': row['event_id'],
                                  'p_join': false
                                }),
                          onDone: refresh);
                    },
                    child: Text(jobs
                        ? lt(context, 'Withdraw', 'திரும்பப் பெறு')
                        : lt(context, 'Cancel', 'ரத்துசெய்')),
                  ),
          );
        },
      );
}

class LocalRecruitmentPage extends StatefulWidget {
  const LocalRecruitmentPage({super.key});

  @override
  State<LocalRecruitmentPage> createState() => _LocalRecruitmentPageState();
}

class _LocalRecruitmentPageState extends State<LocalRecruitmentPage> {
  bool? enabled;
  bool saving = false;
  int postsRevision = 0;

  Future<List<Alert>> _load() async {
    final active = await LocalData.db.rpc('my_local_recruitment') == true;
    final posts = await AlertsService.fetchMine();
    if (mounted && enabled != active) setState(() => enabled = active);
    return (posts ?? (throw StateError('Posts unavailable')))
        .where((post) => post.isJob)
        .toList();
  }

  Future<void> _toggle(bool next) async {
    setState(() => saving = true);
    await localRun(context,
        () => LocalData.change('set_local_recruitment', {'p_enabled': next}),
        onDone: () => setState(() => enabled = next));
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) => LocalList<Alert>(
        key: ValueKey(postsRevision),
        title: lt(context, 'Recruitment', 'பணியாளர் ஆட்சேர்ப்பு'),
        load: _load,
        header: SwitchListTile(
          title:
              Text(lt(context, 'Enable recruitment', 'ஆட்சேர்ப்பை இயக்கவும்')),
          subtitle: Text(lt(
              context,
              'Requires a verified email or phone number.',
              'சரிபார்க்கப்பட்ட மின்னஞ்சல் அல்லது தொலைபேசி எண் தேவை.')),
          value: enabled == true,
          onChanged: enabled == null || saving ? null : _toggle,
        ),
        bottom: enabled == true
            ? FilledButton(
                onPressed: () async {
                  await localOpen(context, const SubmitAlertPage(kind: 'job'));
                  if (mounted) setState(() => postsRevision++);
                },
                child: Text(
                    lt(context, 'Submit a job', 'வேலையைச் சமர்ப்பிக்கவும்')),
              )
            : null,
        item: (context, alert, _) => ListTile(
          title: Text(alert.title),
          subtitle: Text(alert.status),
          onTap: enabled == true
              ? () => localOpen(context, _ApplicantsPage(alert))
              : null,
        ),
      );
}

class _ApplicantsPage extends StatelessWidget {
  const _ApplicantsPage(this.job);
  final Alert job;

  @override
  Widget build(BuildContext context) => LocalList<LocalRow>(
        title: lt(context, 'Applicants', 'விண்ணப்பதாரர்கள்'),
        load: () => LocalData.db
            .from('local_applications')
            .select('id,contact_email,contact_phone,note,status,created_at')
            .eq('job_id', job.id)
            .order('created_at')
            .limit(100),
        item: (context, row, refresh) => localCard(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_status(context, field(row, 'status'))),
            if (field(row, 'note').isNotEmpty)
              SelectableText(field(row, 'note')),
            if (row['contact_email'] != null)
              TextButton(
                  onPressed: () => localLink(
                      context,
                      Uri(scheme: 'mailto', path: field(row, 'contact_email'))
                          .toString()),
                  child: Text(field(row, 'contact_email'))),
            if (row['contact_phone'] != null)
              TextButton(
                  onPressed: () => localLink(
                      context,
                      Uri(scheme: 'tel', path: field(row, 'contact_phone'))
                          .toString()),
                  child: Text(field(row, 'contact_phone'))),
            Wrap(children: [
              for (final status in ['reviewed', 'contacted'])
                if (row['status'] == 'submitted' ||
                    (row['status'] == 'reviewed' && status == 'contacted'))
                  TextButton(
                    onPressed: () => localRun(
                        context,
                        () => LocalData.change('local_application_status',
                            {'p_id': row['id'], 'p_status': status}),
                        onDone: refresh),
                    child: Text(_status(context, status)),
                  ),
            ]),
          ],
        )),
      );
}

class _AttendeesPage extends StatelessWidget {
  const _AttendeesPage(this.event);
  final Alert event;

  @override
  Widget build(BuildContext context) => LocalList<LocalRow>(
        title: lt(context, 'Attendees', 'பங்கேற்பாளர்கள்'),
        load: () => LocalData.db
            .from('local_registrations')
            .select('attendee_name,created_at')
            .eq('event_id', event.id)
            .order('created_at')
            .limit(100),
        item: (context, row, _) => ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(field(row, 'attendee_name')),
        ),
      );
}
