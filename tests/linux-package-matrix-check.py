#!/usr/bin/env python3
"""Check the package names each Linux installer submits to the shared guard."""
import json
import os
import shutil
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / 'scripts/install-packages.sh').read_text()
phase = source.split('\nsimplenet_packages=\n', 1)[1].split(
    '\nconfigure_homebrew_pkgconfig\nif ! dependencies_already_present;', 1)[0]
header = '''set -eu
family=$TEST_FAMILY
ROOT=$TEST_ROOT
network_role=none
install_simpleserve=0
simpleserve_packages=
have_any_editor() { return 0; }
have_cmd() { command -v "$1" >/dev/null 2>&1; }
simplenet_packages=
'''
stub = '''#!/usr/bin/python3
import json, os
from pathlib import Path
import sys
name = Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ['TEST_CALLS'], 'a') as output:
    output.write(json.dumps([name, args]) + '\\n')
if name == 'uname': print('Linux')
elif name == 'rpm': sys.exit(0 if os.environ['TEST_FULL_FFMPEG'] == '1' else 1)
elif name == 'dpkg-query':
    if os.environ['TEST_JACK2'] == '1': print('installed', end='')
    else: sys.exit(1)
'''

with tempfile.TemporaryDirectory(prefix='scriptorium-linux-matrix-') as tmp:
    directory = Path(tmp)
    commands = directory / 'bin'
    commands.mkdir()
    scripts = directory / 'scripts'
    scripts.mkdir()
    shutil.copy(root / 'scripts/ubuntu-media-packages.sh', scripts)
    release = directory / 'os-release'
    release.write_text('ID=debian\nVERSION_ID="13"\n')
    for name in ('apt-get', 'apk', 'dnf', 'zypper', 'pacman', 'xbps-install',
                 'rpm', 'uname', 'dpkg-query', 'debconf-set-selections'):
        p = commands / name
        p.write_text(stub)
        p.chmod(0o755)
    guard = scripts / 'install-missing-packages.sh'
    guard.write_text(stub)
    guard.chmod(0o755)

    def run(family, **options):
        calls = directory / 'calls.jsonl'
        calls.unlink(missing_ok=True)
        env = dict(os.environ, PATH=str(commands) + ':' + os.environ['PATH'],
                   TEST_FAMILY=family, TEST_ROOT=str(directory), TEST_CALLS=str(calls),
                   SCRIPTORIUM_OS_RELEASE_FILE=str(release), TEST_FULL_FFMPEG='0', TEST_JACK2='0')
        env.update(options)
        result = subprocess.run(['sh', '-c', header + phase], env=env,
                                capture_output=True, text=True, timeout=10)
        assert result.returncode == 0, (family, result.stderr)
        calls = [json.loads(line) for line in calls.read_text().splitlines()]
        assert all(name in ('install-missing-packages.sh', 'uname', 'rpm', 'dpkg-query')
                   for name, _ in calls), calls
        plans = [args for name, args in calls if name == 'install-missing-packages.sh']
        assert len(plans) == 1 and plans[0][0] == family, plans
        return plans[0][1:]

    for family in ('debian', 'arch', 'fedora', 'alpine', 'void', 'suse'):
        args = run(family)
        assert any('evince' in a for a in args), family
        ffmpeg_package = {'fedora': 'ffmpeg-free', 'void': 'ffmpeg6'}.get(family, 'ffmpeg')
        assert ffmpeg_package in args, family
        if family in ('alpine', 'void'):
            assert 'nodejs' in args, family
        if family == 'fedora':
            assert 'ffmpeg-free-devel' in args and 'ffmpeg-devel' not in args
        if family == 'suse':
            assert 'pkgconfig(sdl2)' in args
        if family == 'arch':
            assert 'glib2-devel' in args
        if family == 'alpine':
            assert 'calibre' in args and 'libsidplayfp-dev' in args
        assert not {'pipewire-jack', 'pipewire-pulse', 'wireplumber', 'adwaita-icon-theme'} & set(args)
        print('OK', family, 'guarded dependency list')

    args = run('fedora', TEST_FULL_FFMPEG='1')
    assert {'ffmpeg', 'ffmpeg-devel'} <= set(args) and 'ffmpeg-free' not in args
    assert 'libjack-jackd2-dev' in run('debian', TEST_JACK2='1')
    assert 'libjack-jackd2-dev' not in run('debian')
    release.write_text('ID=ubuntu\nVERSION_ID="26.04"\nUBUNTU_CODENAME=resolute\n')
    args = run('debian')
    assert 'libevince-gtk3-dev' in args and 'libevince-dev' not in args
    assert {'libavcodec-dev', 'libavformat-dev'} <= set(args)
    assert not {'libavcodec62', 'libavformat62', 'libswscale9'} & set(args)
    release.write_text('ID=ubuntu\nVERSION_ID="24.04"\nUBUNTU_CODENAME=noble\n')
    args = run('debian')
    assert 'libevince-dev' in args
    assert {'gir1.2-gtk-4.0', 'gir1.2-secret-1', 'python3-ebooklib', 'python3-fitz',
            'python3-lxml', 'python3-pil', 'tesseract-ocr', 'xdg-desktop-portal'} <= set(args)
    assert {'tesseract-ocr-' + lang for lang in 'eng deu ita fra lat grc rus spa'.split()} <= set(args)
print('OK FFmpeg and JACK provider selection and Ubuntu release-specific GTK 3 SDK')
