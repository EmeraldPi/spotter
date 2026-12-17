"""Offline integration tests. Run from the repository root."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


class UpdateTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        for path in subprocess.check_output(['git', 'ls-files'], text=True).splitlines():
            if path.endswith(('.swift', '.pbxproj', 'Package.resolved', 'LICENSE-PROVENANCE.md',
                              'AGENTS.md', 'gotchas.md', 'release-check.sh')):
                dest = self.root / path
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, dest)
        self.locks = sorted(self.root.rglob('Package.resolved'))
        self.data = [json.loads(p.read_text()) for p in self.locks]

    def invoke(self, *args, success=True):
        result = subprocess.run([sys.executable, str(Path('scripts/dependency-update.py').resolve()), *args],
                                cwd=self.root, input=json.dumps(self.data), text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result.stdout.strip()

    def test_no_update(self):
        self.data[0]['originHash'] = 'f' * 64
        before = [p.read_bytes() for p in self.locks]
        self.assertEqual(self.invoke('apply'), 'unchanged')
        self.assertEqual(before, [p.read_bytes() for p in self.locks])

    def test_independent_updates_and_replay(self):
        for identity in ('aetherengine', 'ffmpegbuild', 'smbclient'):
            for lock in self.data:
                pin = next(p for p in lock['pins'] if p['identity'] == identity)
                pin['state'] = {'version': '99.1.2', 'revision': 'a' * 40}
            self.assertEqual(self.invoke('apply'), 'updated')
            self.assertEqual(self.invoke('apply'), 'unchanged')
            for path, lock in zip(self.locks, self.data):
                self.assertEqual(path.read_text(), json.dumps(lock, indent=2, separators=(',', ' : ')) + '\n')

    def test_untrusted_proposals_leave_files_intact(self):
        def snapshot():
            return {p: p.read_bytes() for p in self.root.rglob('*') if p.is_file()}

        before = snapshot()
        for case in ('retag', 'reuse', 'origin', 'libdovi', 'branch', 'duplicate', 'graph', 'hash', 'disagree'):
            with self.subTest(case):
                self.data = [json.loads(p.read_text()) for p in self.locks]
                for lock in self.data:
                    identity = 'libdovi' if case == 'libdovi' else 'aetherengine'
                    pin = next(p for p in lock['pins'] if p['identity'] == identity)
                    if case != 'retag':
                        pin['state']['version'] = '99.1.2'
                    if case != 'reuse':
                        pin['state']['revision'] = 'a' * 40
                    if case == 'origin':
                        pin['location'] = 'https://example.invalid/engine'
                    elif case == 'branch':
                        pin['state']['branch'] = 'main'
                    elif case == 'duplicate':
                        lock['pins'].append(pin)
                    elif case == 'graph':
                        pin['identity'] = 'other'
                    elif case == 'hash':
                        lock['originHash'] = 'invalid'
                    elif case == 'disagree':
                        break
                self.invoke('apply', success=False)
                self.assertEqual(snapshot(), before)

    def test_prepare(self):
        self.invoke('prepare', '99.0.0-beta', success=False)
        self.assertEqual(self.invoke('prepare', '99.0.0'), 'updated')
        self.assertIn('exact: "99.0.0"', (self.root / 'SpotterKit/Package.swift').read_text())
        self.assertIn('version = 99.0.0;', (self.root / 'Spotter.xcodeproj/project.pbxproj').read_text())

    def test_upgrade(self):
        for lock in self.data:
            for pin in lock['pins']:
                if pin['identity'] in ('aetherengine', 'ffmpegbuild'):
                    pin['state'] = {'version': '99.1.2', 'revision': 'a' * 40}
        self.assertEqual(self.invoke('apply'), 'updated')
        for path in self.locks:
            self.assertEqual(json.loads(path.read_text())['pins'], self.data[0]['pins'])
        for path in ['SpotterKit/Package.swift', 'Spotter.xcodeproj/project.pbxproj',
                     'SpotterKit/Sources/SpotterAbout/AboutCatalog.swift', 'scripts/release-check.sh',
                     'SpotterTVUITests/TVSettingsUITests.swift']:
            self.assertIn('99.1.2', (self.root / path).read_text())

    def test_inconsistent_or_unsafe_resolution(self):
        for key, value in [('version', '1.0.0'), ('revision', 'bad'), ('version', '99.0.0-rc1')]:
            self.data = [json.loads(p.read_text()) for p in self.locks]
            for lock in self.data:
                lock['pins'][0]['state'][key] = value
            self.invoke('apply', success=False)
        self.data = [json.loads(p.read_text()) for p in self.locks]
        self.data[0]['pins'].pop()
        self.invoke('apply', success=False)


if __name__ == '__main__':
    unittest.main()
