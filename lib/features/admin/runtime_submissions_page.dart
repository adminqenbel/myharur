import 'package:flutter/material.dart';
import '../../core/services/supabase_config.dart';

class RuntimeSubmissionsPage extends StatefulWidget {
  const RuntimeSubmissionsPage({super.key});
  @override
  State<RuntimeSubmissionsPage> createState() => _RuntimeSubmissionsPageState();
}

class _RuntimeSubmissionsPageState extends State<RuntimeSubmissionsPage> {
  late final Future<List<Map<String, dynamic>>> _data = _load();
  Future<List<Map<String, dynamic>>> _load() async {
    final client = SupabaseConfig.client;
    if (client == null) return [];
    return await client
        .from('runtime_submissions')
        .select('id,page_id,form_id,answers,created_at')
        .order('created_at', ascending: false)
        .limit(30)
        .timeout(const Duration(seconds: 8));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Recent form submissions')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _data,
          builder: (context, s) {
            if (s.hasError) {
              return const Center(
                  child: Text(
                      'Sign in as a super admin with MFA to read submissions.'));
            }
            if (!s.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            if (s.data!.isEmpty) {
              return const Center(child: Text('No submissions yet.'));
            }
            return ListView(children: [
              for (final row in s.data!)
                ExpansionTile(
                    title: Text('${row['form_id']}'),
                    subtitle: Text('${row['created_at']}'),
                    children: [
                      for (final entry in (row['answers'] as Map).entries)
                        ListTile(
                            title: Text('${entry.key}'),
                            subtitle: SelectableText('${entry.value}'))
                    ])
            ]);
          }));
}
