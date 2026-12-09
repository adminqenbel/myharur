"""Owner CLI for UI publication without granting any app user extra privileges.

Uses the Supabase CLI's existing owner login. No service key in source or APK.
Validates by default; --publish and the exact current revision are required to write.
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import uuid

PROJECT = 'sknasxzvajxjincdhhub'


def literal(value):
    return "'" + value.replace("'", "''") + "'"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--file', type=Path)
    source.add_argument('--restore-revision', type=int)
    parser.add_argument('--channel', type=int, choices=[1, 2, 3], default=3)
    parser.add_argument('--expected-revision', type=int)
    parser.add_argument('--note', default='Owner UI publication')
    parser.add_argument('--publish', action='store_true')
    parser.add_argument('--cli', default=shutil.which('supabase'))
    args = parser.parse_args()
    suffix = '' if args.channel == 1 else f'_v{args.channel}'
    validator = 'ui_runtime_document_valid' if args.channel == 1 else f'ui_runtime_document_v{args.channel}_valid'
    if not args.cli or (args.publish and (args.expected_revision or 0) < 1):
        parser.error('Provide --cli, and --expected-revision when publishing')
    if len(args.note) > 160:
        parser.error('Note must be at most 160 characters')
    if args.file:
        if args.file.stat().st_size > (65536 if args.channel == 3 else 32768):
            parser.error('UI document exceeds channel size limit')
        document = json.dumps(json.loads(args.file.read_text(encoding='utf-8')), ensure_ascii=False)
        source_sql = f'{literal(document)}::jsonb'
    else:
        if args.restore_revision < 1:
            parser.error('Invalid restore revision')
        source_sql = f'(select document from public.ui_runtime_history{suffix} where revision={args.restore_revision})'
    if not args.publish:
        sql = f"select revision, min_build, public.{validator}({source_sql}) as draft_valid from public.ui_runtime_config{suffix} where id=1;"
    else:
        # This SQL runs as the CLI's project owner. Public app clients have no
        # UPDATE/INSERT grants and must use the MFA-protected publish RPC.
        tag = '$ui_' + uuid.uuid4().hex + '$'
        while tag in source_sql or tag in args.note:
            tag = '$ui_' + uuid.uuid4().hex + '$'
        asset_check = "if not public.runtime_assets_present(doc) then raise exception 'missing_runtime_asset'; end if;" if args.channel == 3 else ""
        sql = f"""begin;
do {tag}
declare doc jsonb := {source_sql}; rev bigint;
begin
  select revision into rev from public.ui_runtime_config{suffix} where id=1 for update;
  if rev is distinct from {args.expected_revision} then raise exception 'revision_conflict'; end if;
  if not public.{validator}(doc) then raise exception 'invalid_ui_document'; end if;
  {asset_check}
  insert into public.ui_runtime_history{suffix}(revision,document,note) values(rev+1,doc,{literal(args.note)});
  update public.ui_runtime_config{suffix} set revision=rev+1,document=doc,updated_at=now() where id=1;
end {tag};
commit;
select revision,min_build from public.ui_runtime_config{suffix} where id=1;
"""
    with tempfile.TemporaryDirectory(prefix='myharur-ui-') as temp:
        path = Path(temp) / 'publish.sql'
        path.write_text(sql, encoding='utf-8')
        subprocess.run([args.cli, 'db', 'query', f'--remote={PROJECT}',
                        '--file', str(path), '--yes', '--output', 'json'], check=True)


if __name__ == '__main__':
    main()
