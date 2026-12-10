import 'package:flutter/material.dart';

import 'local_data.dart';

enum LocalDirectory {
  hospital('hospital', 'Hospitals', 'மருத்துவமனைகள்'),
  shops('shop', 'Shops', 'கடைகள்'),
  transport('bus', 'Transport', 'போக்குவரத்து'),
  education('education', 'Education', 'கல்வி'),
  schemes('scheme', 'Schemes', 'திட்டங்கள்');

  const LocalDirectory(this.key, this.english, this.tamil);
  final String key, english, tamil;

  String title(BuildContext context) => lt(context, english, tamil);
}

class LocalDirectoryPage extends StatefulWidget {
  const LocalDirectoryPage(this.directory, {super.key, this.onSignIn});
  final LocalDirectory directory;
  final VoidCallback? onSignIn;

  @override
  State<LocalDirectoryPage> createState() => _LocalDirectoryPageState();
}

class _LocalDirectoryPageState extends State<LocalDirectoryPage> {
  String town = 'All';
  bool rail = false;
  bool get transport => widget.directory == LocalDirectory.transport;
  String get kind => rail ? 'rail' : widget.directory.key;

  Future<List<LocalRow>> load() async {
    var query = LocalData.db.from('local_places').select().eq('kind', kind);
    if (town != 'All') query = query.eq('town', town);
    final places = await query.order('title').limit(80);
    if (!transport) return places;
    final departures = await LocalData.db
        .from('local_timetable')
        .select()
        .eq('mode', kind)
        .gte(
            'valid_until',
            DateTime.now()
                .toUtc()
                .add(const Duration(hours: 5, minutes: 30))
                .toIso8601String()
                .substring(0, 10))
        .order('departure')
        .limit(80);
    return [
      ...places,
      for (final row in departures)
        if (town == 'All' ||
            row['origin'] == town ||
            row['destination'] == town)
          {...row, 'is_schedule': true},
    ];
  }

  @override
  Widget build(BuildContext context) => LocalList<LocalRow>(
        key: ValueKey((town, rail)),
        title: widget.directory.title(context),
        load: load,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (transport)
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                        value: false,
                        label: Text(lt(context, 'Bus', 'பேருந்து'))),
                    ButtonSegment(
                        value: true, label: Text(lt(context, 'Rail', 'ரயில்'))),
                  ],
                  selected: {rail},
                  onSelectionChanged: (value) =>
                      setState(() => rail = value.single),
                ),
              DropdownButton<String>(
                value: town,
                onChanged: (value) => setState(() => town = value ?? 'All'),
                items: [
                  DropdownMenuItem(
                      value: 'All',
                      child: Text(
                          lt(context, 'All locations', 'அனைத்து இடங்களும்'))),
                  DropdownMenuItem(
                      value: 'Harur',
                      child: Text(lt(context, 'Harur', 'அரூர்'))),
                  DropdownMenuItem(
                      value: 'Dharmapuri',
                      child: Text(lt(context, 'Dharmapuri', 'தருமபுரி'))),
                ],
              ),
              if (transport)
                Text(lt(
                    context,
                    'Check the official service for departures that do not appear here.',
                    'இங்கு இல்லாத புறப்பாட்டு நேரங்களை அதிகாரப்பூர்வ சேவையில் பார்க்கவும்.')),
            ],
          ),
        ),
        bottom: transport || widget.directory == LocalDirectory.hospital
            ? null
            : FilledButton.icon(
                onPressed: () {
                  if (LocalData.user != null) {
                    localOpen(context, _SuggestionPage(widget.directory, town));
                  } else {
                    widget.onSignIn?.call();
                  }
                },
                icon: const Icon(Icons.add),
                label: Text(LocalData.user != null
                    ? lt(context, 'Suggest a listing',
                        'பட்டியலைப் பரிந்துரைக்கவும்')
                    : lt(context, 'Sign in to suggest a listing',
                        'பரிந்துரைக்க உள்நுழையவும்')),
              ),
        item: (context, row, _) => _PlaceCard(row),
      );
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard(this.row);
  final LocalRow row;

  @override
  Widget build(BuildContext context) {
    final schedule = row['is_schedule'] == true;
    final title = schedule
        ? '${field(row, 'origin')} → ${field(row, 'destination')}'
        : field(row, 'title');
    final address = field(row, 'address');
    final phone = field(row, 'phone');
    return localCard(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        if (schedule)
          Text(
              "${field(row, 'departure')} IST · ${field(row, 'service_days')}\n${field(row, 'service')} ${field(row, 'via')}"),
        if (!schedule) Text(field(row, 'town')),
        if (field(row, 'details').isNotEmpty) Text(field(row, 'details')),
        if (address.isNotEmpty) Text(address),
        Text(
            "${lt(context, 'Checked', 'சரிபார்த்த தேதி')} ${field(row, 'verified_on')}"),
        Wrap(
          children: [
            if (phone.isNotEmpty)
              TextButton(
                onPressed: () => localLink(
                    context,
                    Uri(
                            scheme: 'tel',
                            path: phone.replaceAll(RegExp(r'[^+0-9]'), ''))
                        .toString()),
                child: Text(phone),
              ),
            if (address.isNotEmpty)
              TextButton(
                onPressed: () => localLink(
                    context,
                    Uri.https('www.google.com', '/maps/dir/', {
                      'api': '1',
                      'destination': '$title, $address'
                    }).toString()),
                child: Text(lt(context, 'Directions', 'வழித்தடம்')),
              ),
            TextButton(
              onPressed: () => localLink(context, field(row, 'source_url')),
              child: Text(lt(context, 'Source', 'ஆதாரம்')),
            ),
          ],
        ),
      ],
    ));
  }
}

class _SuggestionPage extends StatefulWidget {
  const _SuggestionPage(this.directory, this.town);
  final LocalDirectory directory;
  final String town;

  @override
  State<_SuggestionPage> createState() => _SuggestionPageState();
}

class _SuggestionPageState extends State<_SuggestionPage> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  final details = TextEditingController();
  final source = TextEditingController();
  final address = TextEditingController();
  final phone = TextEditingController();
  late String town = widget.town == 'Dharmapuri' ? widget.town : 'Harur';
  bool saving = false;

  @override
  void dispose() {
    for (final controller in [title, details, source, address, phone]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    await localRun(
        context,
        () => LocalData.change('local_suggest_place', {
              'p_kind': widget.directory.key,
              'p_town': town,
              'p_title': title.text,
              'p_details': details.text,
              'p_source': source.text,
              'p_address': address.text,
              'p_phone': phone.text,
            }), onDone: () {
      Navigator.pop(context);
      localMessage(context,
          lt(context, 'Sent for review', 'மதிப்பாய்வுக்கு அனுப்பப்பட்டது'));
    });
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    Widget input(TextEditingController c, String label, int max,
            {int min = 0, bool url = false}) =>
        TextFormField(
          controller: c,
          decoration: InputDecoration(labelText: label),
          maxLength: max,
          validator: (value) {
            final text = value?.trim() ?? '';
            final link = Uri.tryParse(text);
            if (url &&
                (link?.scheme != 'https' ||
                    link?.host.isEmpty != false ||
                    link!.userInfo.isNotEmpty)) {
              return lt(context, 'Enter a public HTTPS source',
                  'பொது HTTPS ஆதாரத்தை உள்ளிடவும்');
            }
            if (text.length < min) {
              return lt(
                  context, 'Enter more detail', 'கூடுதல் விவரத்தை உள்ளிடவும்');
            }
            return null;
          },
        );
    return Scaffold(
      appBar: AppBar(
          title: Text(
              lt(context, 'Suggest a listing', 'பட்டியலைப் பரிந்துரைக்கவும்'))),
      body: Form(
        key: form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          DropdownButton<String>(
            value: town,
            onChanged: saving ? null : (value) => setState(() => town = value!),
            items: [
              DropdownMenuItem(
                  value: 'Harur', child: Text(lt(context, 'Harur', 'அரூர்'))),
              DropdownMenuItem(
                  value: 'Dharmapuri',
                  child: Text(lt(context, 'Dharmapuri', 'தருமபுரி'))),
            ],
          ),
          input(title, lt(context, 'Listing name', 'பட்டியல் பெயர்'), 120,
              min: 2),
          input(
              details,
              lt(context, 'What should we add or correct?',
                  'எதைச் சேர்க்க அல்லது திருத்த வேண்டும்?'),
              1200,
              min: 5),
          input(source, lt(context, 'Public source link', 'பொது ஆதார இணைப்பு'),
              800,
              url: true),
          input(address, lt(context, 'Public address', 'பொது முகவரி'), 250),
          input(phone, lt(context, 'Public phone', 'பொது தொலைபேசி'), 24),
          FilledButton(
              onPressed: saving ? null : submit,
              child: Text(lt(
                  context, 'Send for review', 'மதிப்பாய்வுக்கு அனுப்பவும்'))),
        ]),
      ),
    );
  }
}

class LocalDirectoryReviewPage extends StatelessWidget {
  const LocalDirectoryReviewPage({super.key});

  @override
  Widget build(BuildContext context) => LocalList<LocalRow>(
        title: lt(context, 'Directory submissions', 'அடைவு சமர்ப்பிப்புகள்'),
        load: () => LocalData.db
            .from('local_place_suggestions')
            .select()
            .eq('status', 'pending')
            .order('created_at', ascending: true)
            .limit(75),
        item: (context, row, refresh) => localCard(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(field(row, 'title'),
                style: Theme.of(context).textTheme.titleMedium),
            Text("${field(row, 'kind')} · ${field(row, 'town')}"),
            Text(field(row, 'details')),
            if (row['address'] != null) Text(field(row, 'address')),
            if (row['phone'] != null) Text(field(row, 'phone')),
            TextButton(
                onPressed: () => localLink(context, field(row, 'source_url')),
                child: Text(
                    lt(context, 'Check source', 'ஆதாரத்தைச் சரிபார்க்கவும்'))),
            Wrap(children: [
              for (final publish in [false, true])
                TextButton(
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                              content: Text(publish
                                  ? lt(
                                      context,
                                      'Publish this listing after verifying the source and public contact details?',
                                      'ஆதாரத்தையும் பொது தொடர்பு விவரங்களையும் சரிபார்த்துப் பட்டியலை வெளியிடவா?')
                                  : lt(context, 'Reject this submission?',
                                      'இந்தச் சமர்ப்பிப்பை நிராகரிக்கவா?')),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: Text(
                                        lt(context, 'Cancel', 'ரத்துசெய்'))),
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
                        () => LocalData.change('local_review_place',
                            {'p_id': row['id'], 'p_publish': publish}),
                        onDone: refresh);
                  },
                  child: Text(publish
                      ? lt(context, 'Publish', 'வெளியிடு')
                      : lt(context, 'Reject', 'நிராகரி')),
                ),
            ]),
          ],
        )),
      );
}
