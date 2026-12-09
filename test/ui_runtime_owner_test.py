"""Checks the owner publisher's mutation guard and safe SQL generation offline."""
import importlib.util
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('publisher', Path(__file__).parents[1] / 'tools/publish_ui_runtime.py')
publisher = importlib.util.module_from_spec(spec)
spec.loader.exec_module(publisher)


class PublisherTests(unittest.TestCase):
    def invoke(self, *args):
        captured = []

        def run(command, **kwargs):
            captured.append(Path(command[command.index('--file') + 1]).read_text(encoding='utf-8'))
            self.assertIn('--remote=sknasxzvajxjincdhhub', command)
            self.assertTrue(kwargs['check'])

        with patch.object(sys, 'argv', ['publisher', '--cli', 'supabase', *args]), patch.object(publisher.subprocess, 'run', side_effect=run):
            publisher.main()
        return captured[0]

    def test_validation_is_read_only(self):
        sql = self.invoke('--file', str(Path(__file__).parents[1] / 'design/ui-runtime/runtime3.json'))
        self.assertIn('draft_valid', sql)
        self.assertIn('public.ui_runtime_config_v3', sql)
        self.assertNotIn('update public.', sql)
        self.assertNotIn('insert into', sql)

    def test_legacy_channel_is_explicit_and_isolated(self):
        sql = self.invoke('--channel', '1', '--restore-revision', '1', '--publish', '--expected-revision', '2')
        self.assertIn('update public.ui_runtime_config set', sql)
        self.assertIn('public.ui_runtime_history where', sql)
        self.assertNotIn('_v2', sql)

    def test_publish_requires_an_exact_revision(self):
        with patch.object(sys, 'argv', ['publisher', '--cli', 'supabase', '--restore-revision', '1', '--publish']), patch.object(publisher.subprocess, 'run') as run:
            with self.assertRaises(SystemExit):
                publisher.main()
            run.assert_not_called()

    def test_document_cannot_close_the_plpgsql_body(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'ui.json'
            path.write_text('{"title":"$owner$ and it\u0027s text"}', encoding='utf-8')
            sql = self.invoke('--file', str(path), '--publish', '--expected-revision', '7', '--note', "Owner's $owner$ note")
        tag = re.search(r'do (\$ui_[a-f0-9]+\$)', sql).group(1)
        self.assertEqual(sql.count(tag), 2)
        self.assertIn('rev is distinct from 7', sql)
        self.assertIn("Owner''s $owner$ note", sql)
        self.assertIn('for update', sql)
        self.assertIn('commit;', sql)


if __name__ == '__main__':
    unittest.main()
