#!/system/bin/sh
set -eu

exec /data/adb/debian-shell --enter python3 - "$@" <<'PY'
import argparse
import json
import subprocess


TARGETS = (
    ('10.30.0.26', 8080),
    ('10.30.0.27', 80),
    ('10.30.0.27', 443),
    ('10.30.0.28', 3003),
    ('10.30.0.28', 5001),
)
PRIORITY = '99'
TAILNET_TABLE = '52'
RULE_PROTOCOL = '243'

parser = argparse.ArgumentParser()
parser.add_argument('action', choices=('apply', 'remove'), nargs='?', default='apply')
args = parser.parse_args()

rules = json.loads(subprocess.check_output(
    ('ip', '-4', '-j', '-details', '-N', 'rule', 'show', 'pref', PRIORITY), text=True,
))
for address, port in TARGETS:
    rule = dict(dst=address, src='all', iif='cni0', ipproto='ipproto-6', dport=port,
                table=TAILNET_TABLE, protocol=RULE_PROTOCOL)
    exists = any(all(current.get(key) == value for key, value in rule.items()) for current in rules)
    if (args.action == 'apply') == exists:
        continue
    operation = 'add' if args.action == 'apply' else 'del'
    subprocess.run((
        'ip', '-4', 'rule', operation, 'pref', PRIORITY, 'to', f'{address}/32', 'iif', 'cni0',
        'ipproto', 'tcp', 'dport', str(port), 'lookup', TAILNET_TABLE, 'protocol', RULE_PROTOCOL,
    ), check=True)
PY
