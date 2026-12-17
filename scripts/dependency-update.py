"""Prepare exact engine pins or replay a validated pair of SwiftPM lockfiles."""
import json
from pathlib import Path
import re
import sys


LOCKS = [Path('Spotter.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved'),
         Path('SpotterKit/Package.resolved')]
ABOUT = 'SpotterKit/Sources/SpotterAbout/'
NAMES = {'aetherengine': 'AetherEngine', 'ffmpegbuild': 'FFmpegBuild',
         'libdovi': 'LibDovi', 'smbclient': 'SMBClient'}


def version(value):
    if not re.fullmatch(r'[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}', value):
        raise ValueError('Expected a stable numeric release tag')
    return tuple(map(int, value.split('.')))


def pins(lock):
    result = {p['identity']: p for p in lock['pins']}
    if lock['version'] != 3 or len(lock['pins']) != len(NAMES) or result.keys() != NAMES.keys():
        raise ValueError('Package graph changed; inspect new dependencies manually')
    return result


def edits(old, new, prepare=False):
    changes = {}

    def replace(filename, before, after, count=1):
        path = Path(filename)
        text = changes.get(path, path.read_text())
        if text.count(before) != count:
            raise ValueError(f'Unexpected pin layout in {path}: {before}')
        changes[path] = text.replace(before, after)

    engine = old['aetherengine']['state']['version']
    target = new['aetherengine']['state']['version']
    if engine != target:
        replace('SpotterKit/Package.swift', f'AetherEngine", exact: "{engine}"', f'AetherEngine", exact: "{target}"')
        replace('Spotter.xcodeproj/project.pbxproj', f'version = {engine};', f'version = {target};')
        if not prepare:
            for filename, count in [('SpotterTests/AboutPresentationTests.swift', 1),
                                    ('SpotterTVTests/TVBundleTests.swift', 1),
                                    ('SpotterTVUITests/TVAccessibilityAuditUITests.swift', 2),
                                    ('SpotterTVUITests/TVSettingsUITests.swift', 1)]:
                replace(filename, engine, target, count)
    if prepare:
        return changes

    for identity, name in NAMES.items():
        a, b = old[identity]['state'], new[identity]['state']
        if a == b:
            continue
        v, w = a['version'], b['version']
        for filename in ('AGENTS.md', 'docs/agents/gotchas.md'):
            replace(filename, f'{name} {v}', f'{name} {w}')
        replace('scripts/release-check.sh', f'"{identity}": ("{v}", "{a["revision"][:7]}")',
                f'"{identity}": ("{w}", "{b["revision"][:7]}")')
        if identity == 'smbclient':
            continue
        replace(ABOUT + 'LICENSE-PROVENANCE.md', f'{v} / {a["revision"]}', f'{w} / {b["revision"]}',
                2 if identity == 'aetherengine' else 1)
        field = 'aetherEngineVersion' if identity == 'aetherengine' else 'ffmpegVersion'
        replace(ABOUT + 'AboutCatalog.swift', f'{field} = "{v}"', f'{field} = "{w}"')
        tests = 'SpotterKit/Tests/SpotterAboutTests/AboutCatalogTests.swift'
        if identity == 'aetherengine':
            replace(tests, f'== "{v}"', f'== "{w}"', 2)
        else:
            replace(tests, f'FFmpegBuild {v}"', f'FFmpegBuild {w}"')
            replace(tests, f'FFmpegBuild/releases/tag/{v}"', f'FFmpegBuild/releases/tag/{w}"')
        replace(tests, f'{name}/tree/{v}"', f'{name}/tree/{w}"')
    return changes


def apply(current, proposed):
    first, second = proposed
    old, new = pins(current[0]), pins(first)
    if pins(current[1]) != old or pins(second) != new:
        raise ValueError('Lockfiles disagree')
    for identity, pin in new.items():
        if pin == old[identity]:
            continue
        state = pin['state']
        prior = old[identity]['state']
        if (identity == 'libdovi' or pin != {**old[identity], 'state': state}
                or set(state) != {'version', 'revision'}
                or version(state['version']) <= version(prior['version'])
                or not re.fullmatch('[0-9a-f]{40}', state['revision'])
                or state['revision'] == prior['revision']):
            raise ValueError(f'{identity}: unsafe update or manual disclosure review required')
    if new == old:
        return {}
    changes = edits(old, new)
    # Reconstruct from trusted files; never apply a patch from a build runner.
    for path, base, resolved in zip(LOCKS, current, proposed):
        if not re.fullmatch('[0-9a-f]{64}', resolved['originHash']):
            raise ValueError('Invalid origin hash')
        base['originHash'] = resolved['originHash']
        for pin in base['pins']:
            pin['state'] = new[pin['identity']]['state']
        changes[path] = json.dumps(base, indent=2, separators=(',', ' : ')) + '\n'
    return changes


if __name__ == '__main__':
    current = [json.loads(path.read_text()) for path in LOCKS]
    if sys.argv[1:] == ['apply']:
        changes = apply(current, json.load(sys.stdin))
    elif len(sys.argv) == 3 and sys.argv[1] == 'prepare':
        old = pins(current[0])
        tag = sys.argv[2]
        if version(tag) < version(old['aetherengine']['state']['version']):
            raise ValueError('Latest release is older than the current pin')
        changes = edits(old, {'aetherengine': {'state': {'version': tag}}}, prepare=True)
    else:
        sys.exit('Usage: dependency-update.py prepare VERSION | apply < lockfiles.json')
    for path, text in changes.items():
        path.write_text(text)
    print('updated' if changes else 'unchanged')
