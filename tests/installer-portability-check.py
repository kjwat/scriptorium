#!/usr/bin/env python3
"""Check portable initialization of the installer."""
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
installer = (root / 'install.sh').read_text()
commands = installer.split('EXPECTED_SIMPLESUITE_COMMANDS=()\n', 1)[1].split(
    'declare -a EXPECTED_SIMPLESUITE_HELPERS=', 1)[0]
shells = ['bash']
if os.environ.get('SCRIPTORIUM_TEST_BASH32'):
    shells.append(os.environ['SCRIPTORIUM_TEST_BASH32'])
for shell in shells:
    subprocess.run([shell, '-n', str(root / 'install.sh')], check=True)
for host in ('Linux', 'Darwin'):
    # macOS ships Bash 3.2, without mapfile/readarray. Disable the builtin
    # while exercising the actual initialization rather than a replacement.
    script = '''set -euo pipefail
enable -n mapfile 2>/dev/null || :
HOST_OS=$TEST_HOST
scriptorium_suite_programs() { printf '%s\\n' simplewords simplebook; }
EXPECTED_SIMPLESUITE_COMMANDS=()
''' + commands + '''
[[ ${EXPECTED_SIMPLESUITE_COMMANDS[0]} == simplewords ]]
[[ ${EXPECTED_SIMPLESUITE_COMMANDS[1]} == simplebook ]]
[[ " ${EXPECTED_SIMPLESUITE_COMMANDS[*]} " == *" simpleterm "* ]]
'''
    for shell in shells:
        subprocess.run([shell, '-c', script], env=dict(os.environ, TEST_HOST=host), check=True)
print('OK macOS-compatible installer initialization')
