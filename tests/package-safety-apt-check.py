#!/usr/bin/env python3
"""Real APT and dpkg transactions confined to a disposable root and file repo.

No host package database, APT source, cache, log, or installed file is written.
The id shim lets the installer exercise its privileged branch as an ordinary
user; dpkg itself uses --force-not-root and an explicit private --root.
"""
import hashlib
import os
from pathlib import Path
import pwd
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GUARD = ROOT / 'scripts/install-missing-packages.sh'
tools = {name: shutil.which(name) for name in ('apt-get', 'dpkg', 'dpkg-query', 'dpkg-deb', 'dpkg-scanpackages')}
if not all(tools.values()):
    raise SystemExit('Native APT safety check requires apt-get and dpkg development tools.')


def command(args, **options):
    result = subprocess.run(args, capture_output=True, text=True, timeout=45, **options)
    assert result.returncode == 0, (args, result.stdout, result.stderr)
    return result.stdout


with tempfile.TemporaryDirectory(prefix='scriptorium-native-apt-') as tmp:
    base = Path(tmp)
    repo, binary = base / 'repo', base / 'bin'
    repo.mkdir()
    binary.mkdir()

    def package(name, version='1.0', depends='', payload='usr/share/scriptorium-fixture/data', script=''):
        source = base / f'{name}-{version}'
        control = source / 'DEBIAN'
        control.mkdir(parents=True)
        text = (f'Package: {name}\nVersion: {version}\nArchitecture: all\n'
                'Maintainer: Scriptorium Tests <tests@example.invalid>\nDescription: Disposable safety fixture\n')
        if depends:
            text += f'Depends: {depends}\n'
        (control / 'control').write_text(text)
        if script:
            (control / 'postinst').write_text(script)
            (control / 'postinst').chmod(0o755)
        target = source / payload
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(name)
        # Current-user ownership permits native dpkg to unpack without root.
        command([tools['dpkg-deb'], '--build', str(source), str(repo / f'{name}_{version}_all.deb')])

    package('existing', '2.0', payload='usr/share/scriptorium-fixture/existing')
    package('fixture-runtime', payload='usr/lib/scriptorium-fixture/runtime')
    package('fixture-sdk', depends='fixture-runtime (= 1.0)')
    package('fixture-conflict', depends='existing (>= 2.0)')
    package('fixture-data', payload='usr/share/fonts/truetype/fixture.ttf')
    package('fixture-postinst', script='#!/bin/sh\nfc-cache -f\n')
    (repo / 'Packages').write_text(command([tools['dpkg-scanpackages'], '.'], cwd=repo))

    for scenario, requested, success in (
            ('safe', 'fixture-sdk', True),
            ('conflict', 'fixture-conflict', False),
            ('empty-index', 'fixture-sdk', False),
            ('font-files', 'fixture-data', False),
            ('font-script', 'fixture-postinst', False)):
        case = base / scenario
        system = case / 'root'
        database = system / 'var/lib/dpkg'
        database.mkdir(parents=True)
        (database / 'updates').mkdir()
        initial = ('Package: existing\nStatus: install ok installed\nPriority: optional\n'
                   'Section: misc\nArchitecture: all\nVersion: 1.0\n'
                   'Maintainer: Scriptorium Tests <tests@example.invalid>\nDescription: existing fixture\n\n')
        (database / 'status').write_text(initial)
        (database / 'info').mkdir()
        (database / 'info/existing.list').write_text('/.\n/usr/share/scriptorium-fixture/existing\n')
        existing = system / 'usr/share/scriptorium-fixture/existing'
        existing.parent.mkdir(parents=True)
        existing.write_text('preserve existing content')
        (database / 'info/existing.md5sums').write_text(
            hashlib.md5(existing.read_bytes()).hexdigest() + '  usr/share/scriptorium-fixture/existing\n')
        for path in ('state/lists/partial', 'cache/archives/partial', 'log'):
            (case / path).mkdir(parents=True)
        source_list = case / 'sources.list'
        source_list.write_text(f'deb [trusted=yes] file:{repo} ./\n')
        apt_config = case / 'apt.conf'
        apt_config.write_text(f'''
Dir::Etc::parts "-";
Dir::Etc::main "-";
Dir::Etc::sourcelist "{source_list}";
Dir::Etc::sourceparts "-";
Dir::State "{case / 'state'}";
Dir::State::status "{database / 'status'}";
Dir::Cache "{case / 'cache'}";
Dir::Cache::archives "{case / 'cache/archives'}";
Dir::Log "{case / 'log'}";
Dir::Bin::dpkg "{binary / 'dpkg'}";
APT::Sandbox::User "{pwd.getpwuid(os.getuid()).pw_name}";
Acquire::Languages "none";
Debug::NoLocking "true";
''')
        # All shims contain literal private paths; no host dpkg fallback exists.
        scripts = {
            'id': '#!/bin/sh\nprintf "0\\n"\n',
            'dpkg': f'#!/bin/sh\nexec {tools["dpkg"]} --root={system} --log={case / "dpkg.log"} --force-not-root "$@"\n',
            'dpkg-query': f'#!/bin/sh\nexec {tools["dpkg-query"]} --admindir={database} "$@"\n',
            'apt-get': f'#!/bin/sh\nprintf "%s\\n" "$1" >> "{case / "apt-calls"}"\nexec {tools["apt-get"]} "$@"\n',
        }
        for name, text in scripts.items():
            target = binary / name
            target.write_text(text)
            target.chmod(0o755)
        env = dict(os.environ, APT_CONFIG=str(apt_config), PATH=f'{binary}:/usr/bin:/bin')
        if scenario != 'empty-index':
            command([tools['apt-get'], 'update'], env=env)
        result = subprocess.run(['sh', str(GUARD), 'debian', requested], env=env,
                                text=True, capture_output=True, timeout=45)
        assert (result.returncode == 0) == success, (scenario, result.stdout, result.stderr)
        assert (case / 'apt-calls').read_text().splitlines() == ['install'] * (
            1 if scenario in ('empty-index', 'conflict') else 2), scenario
        if scenario == 'empty-index':
            assert 'Unable to locate package fixture-sdk' in result.stdout + result.stderr
        assert existing.read_text() == 'preserve existing content'
        versions = command([str(binary / 'dpkg-query'), '-W', '-f=${Package} ${Version}\n'], env=env)
        assert 'existing 1.0\n' in versions and 'existing 2.0' not in versions
        if success:
            assert 'fixture-sdk 1.0\n' in versions and 'fixture-runtime 1.0\n' in versions
            assert (system / 'usr/lib/scriptorium-fixture/runtime').is_file()
        else:
            assert versions == 'existing 1.0\n', (scenario, versions)
            assert not (system / 'usr/share/fonts').exists()
        print(f'OK native APT: {scenario}; original package preserved')
