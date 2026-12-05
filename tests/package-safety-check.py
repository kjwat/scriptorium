#!/usr/bin/env python3
"""Exercise the shared transaction boundary without touching host packages."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GUARD = ROOT / 'scripts/install-missing-packages.sh'
STUB = r'''#!/usr/bin/python3
import json, os, pathlib, subprocess, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ['CALLS'], 'a') as output:
    output.write(json.dumps([name, args]) + '\n')
scenario = os.environ.get('SCENARIO', 'safe')
installed = ('existing', 'libdrm2', 'libgl1-mesa-dri', 'systemd', 'libc6')
if name == 'id': print('0')
elif name == 'dpkg':
    if scenario == 'unfinished': print('unfinished configuration')
elif name == 'dpkg-query':
    if args[-1].startswith('-f='):
        for package in installed: print(package, '1.0', 'amd64', 'installed')
        if scenario == 'race-installed-sdk' and pathlib.Path(os.environ['RACE']).exists():
            print('missing-sdk 0.9 amd64 installed')
    elif args[-1] in installed: print('installed', end='')
    else: sys.exit(1)
elif name == 'apt-config':
    print('DPkg::Pre-Install-Pkgs:: \"/bin/true\";')
elif name == 'dpkg-deb':
    if args[0] == '--contents':
        path = './usr/lib/libfixture.so'
        if scenario == 'font-file': path = './usr/share/fonts/truetype/injected.ttf'
        if scenario == 'theme-file': path = './etc/gtk-3.0/settings.ini'
        print('-rw-r--r-- root/root 1 2026-01-01 00:00', path)
    elif args[0] == '--control':
        if scenario == 'font-script':
            (pathlib.Path(args[-1]) / 'postinst').write_text('#!/bin/sh\nfc-cache -f\n')
elif name == 'apt-get':
    assert args[0] == 'install', args
    assert {'--no-upgrade', '--no-remove', '--no-install-recommends'} <= set(args)
    assert 'APT::Get::AutomaticRemove=false' in args
    assert 'existing' not in args
    if '--simulate' in args:
        if scenario == 'solver-error': print('Unmet dependencies: sdk requires newer libdrm2'); sys.exit(100)
        changes = {
            'upgrade': 'Inst libdrm2 [1.0] (2.0 Ubuntu [amd64])',
            'mesa': 'Inst libgl1-mesa-dri [1.0] (2.0 Ubuntu [amd64])',
            'systemd': 'Inst systemd [1.0] (2.0 Ubuntu [amd64])',
            'downgrade': 'Inst existing [1.0] (0.9 Ubuntu [amd64])',
            'remove': 'Remv existing [1.0]',
            'reinstall': 'Inst existing [1.0] (1.0 Ubuntu [amd64])',
            'existing-no-bracket': 'Inst existing (2.0 Ubuntu [amd64])',
            'configure': 'Conf existing (1.0 Ubuntu [amd64])',
            'transitive-font': 'Inst fonts-injected (1.0 Ubuntu [all])',
            'transitive-freetype': 'Inst libfreetype6 (1.0 Ubuntu [amd64])',
            'transitive-theme': 'Inst adwaita-icon-theme (1.0 Ubuntu [all])',
            'transitive-kernel': 'Inst linux-image-fixture (1.0 Ubuntu [amd64])',
        }
        print('Inst missing-sdk (1.0 Ubuntu [amd64])')
        if scenario in changes: print(changes[scenario])
        if scenario == 'bad-summary': print('1 upgraded, 1 newly installed, 0 to remove.')
        elif scenario == 'no-summary': pass
        else: print('0 upgraded, 1 newly installed, 0 to remove and 3 not upgraded.')
    else:
        config = pathlib.Path(args[args.index('-c') + 1]).read_text()
        hook = config.split('DPkg::Pre-Install-Pkgs:: \"', 1)[1].split('\"', 1)[0]
        assert config.startswith('#clear DPkg::Pre-Install-Pkgs;')
        assert config.index(hook) < config.index('/bin/true')
        assert 'missing-sdk:amd64=1.0' in args
        assert f'DPkg::Tools::Options::{hook}::Version=3' in args
        if scenario == 'skip-hook': sys.exit(0)
        package, old, new = 'missing-sdk', '-', '1.0'
        if scenario == 'race-existing': package, old, new = 'libdrm2', '1.0', '2.0'
        if scenario == 'race-installed-sdk':
            pathlib.Path(os.environ['RACE']).touch()
            old = '0.9'
        if scenario == 'race-new': package = 'unreviewed'
        if scenario == 'race-version': new = '2.0'
        action = '/tmp/fixture.deb'
        if scenario == 'race-remove': package, old, new, action = 'existing', '1.0', '-', '**REMOVE**'
        protocol = 'VERSION 2' if scenario == 'old-protocol' else 'VERSION 3'
        data = f'{protocol}\nAPT::Architecture=amd64\n\n{package} {old} - none < {new} amd64 none {action}\n'
        result = subprocess.run([hook], input=data, text=True)
        if result.returncode: sys.exit(result.returncode)
        if scenario in ('font-file', 'font-script', 'theme-file'): raise AssertionError('unsafe unpack permitted')
        pathlib.Path(os.environ['COMMITTED']).write_text('unpacked fixture')
else:
    # Non-APT package managers may only query installed state.
    if name == 'pacman': assert args[0] == '-Q'
    elif name == 'rpm': assert args[:2] == ['-q', '--whatprovides']
    elif name == 'apk': assert args[:2] == ['info', '-e']
    elif name == 'pkg': assert args[:2] == ['info', '-e']
    elif name == 'brew': assert args[0] == 'list'
    elif name != 'xbps-query': raise AssertionError((name, args))
    sys.exit(0 if scenario == 'present' else 1)
'''

with tempfile.TemporaryDirectory(prefix='scriptorium-package-safety-') as tmp:
    base = Path(tmp)
    binary = base / 'bin'
    binary.mkdir()
    for command in ('id', 'dpkg', 'dpkg-query', 'dpkg-deb', 'apt-get', 'apt-config', 'pacman',
                    'rpm', 'apk', 'xbps-query', 'pkg', 'brew'):
        path = binary / command
        path.write_text(STUB)
        path.chmod(0o755)
    calls, committed = base / 'calls', base / 'committed'

    def run(scenario='safe', family='debian', packages=('existing', 'missing-sdk')):
        race = base / 'raced'
        race.unlink(missing_ok=True)
        calls.unlink(missing_ok=True)
        committed.unlink(missing_ok=True)
        env = dict(os.environ, PATH=f'{binary}:/usr/bin:/bin', CALLS=str(calls),
                   COMMITTED=str(committed), RACE=str(race), SCENARIO=scenario)
        result = subprocess.run(['sh', str(GUARD), family, *packages], env=env,
                                capture_output=True, text=True, timeout=15)
        recorded = [json.loads(line) for line in calls.read_text().splitlines()] if calls.exists() else []
        return result, recorded

    result, recorded = run()
    assert result.returncode == 0, result.stderr
    assert committed.exists()
    apt = [args for name, args in recorded if name == 'apt-get']
    assert len(apt) == 2 and '--simulate' in apt[0] and '--simulate' not in apt[1]
    assert apt[0][-1] == 'missing-sdk'
    result, recorded = run(packages=('existing',))
    assert result.returncode == 0 and not any(name == 'apt-get' for name, _ in recorded)
    simulation_refusals = ('upgrade', 'mesa', 'systemd', 'downgrade', 'remove', 'reinstall',
                           'existing-no-bracket', 'configure', 'transitive-font',
                           'transitive-freetype', 'transitive-theme', 'transitive-kernel',
                           'bad-summary', 'no-summary', 'solver-error', 'unfinished')
    commit_refusals = ('race-existing', 'race-installed-sdk', 'race-new', 'race-version', 'race-remove',
                       'old-protocol', 'font-file', 'font-script', 'theme-file', 'skip-hook')
    for scenario in simulation_refusals + commit_refusals:
        result, recorded = run(scenario)
        assert result.returncode != 0 and not committed.exists(), (scenario, result.stdout, result.stderr)
        if scenario in simulation_refusals:
            assert not any(name == 'apt-get' and '--simulate' not in args for name, args in recorded), scenario
    for package in ('fonts-new', 'libfreetype6', 'fontconfig', 'adwaita-icon-theme',
                    'linux-image-new', 'linux-firmware', 'pipewire-pulse', 'libgl1-mesa-dri-new',
                    '--allow-downgrades', 'existing-', 'bad*', 'bad=2.0', './bad.deb'):
        result, recorded = run(packages=(package,))
        assert result.returncode != 0 and not any(name == 'apt-get' for name, _ in recorded), package
    for family in ('arch', 'fedora', 'yum', 'suse', 'alpine', 'void', 'freebsd', 'macos', 'gentoo'):
        result, recorded = run(family=family, packages=('missing-sdk',))
        assert result.returncode != 0 and not committed.exists(), family
        assert 'No package-manager transaction was executed' in result.stderr, result.stderr
        if family != 'gentoo':
            result, recorded = run('present', family, ('existing',))
            assert result.returncode == 0, (family, result.stderr)
    for scenario in ('safe', 'upgrade', 'race-existing'):
        assert 'autoremove' not in '\n'.join(str(item) for item in run(scenario)[1])
print(f'OK missing-only install; {len(simulation_refusals + commit_refusals)} unsafe plans/actions refused; '
      'protected packages; all manager families fail closed')
