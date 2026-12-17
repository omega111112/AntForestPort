#!/bin/sh
set -eu

root="$(dirname "$0")/.."
entry="$root/PortEntry.m"

echo "[1/3] Extracting settings panel constraint block..."
python - "$entry" <<'PY'
import re, sys, collections
s = open(sys.argv[1], 'rb').read().decode('utf-8')
a = s.index('[quietTipCard.topAnchor constraintEqualToAnchor:contentView.topAnchor')
b = s.index('[loveTreeSwitch.trailingAnchor', a)
blk = s[a:b]

# No view may get two top constraints (the merge bug pinned schedule to both riskCooldown and loveTree)
tops = collections.Counter(re.findall(r'\[(\w+)\.topAnchor constraintEqualToAnchor:', blk))
dup = {k: v for k, v in tops.items() if v > 1}
assert not dup, "duplicate topAnchor constraints: %r" % dup

# Expected chain order for the top rows
pairs = [
    ("quietTipCard", "contentView"),
    ("speedCard", "quietTipCard"),
    ("riskCooldown", "speedCard"),
    ("quietWindow", "riskCooldown"),
    ("loveTree", "quietWindow"),
    ("schedule", "loveTree"),
    ("step", "schedule"),
    ("blacklist", "rainGrant"),
    ("reviveSettingsRow", "blacklist"),
    ("earn", "reviveSettingsRow"),
    ("manorSettingsRow", "manorTasks"),
    ("antVillage", "manorSettingsRow"),
    ("keepAliveRow", "shutdownRow"),
    ("villageStallHours", "antVillage"),
    ("villageKick", "villageStallHours"),
    ("patrolNew", "villageKick"),
]
for child, parent in pairs:
    if child == "quietTipCard":
        pat = "[quietTipCard.topAnchor constraintEqualToAnchor:contentView.topAnchor constant:14]"
    else:
        pat = "[%s.topAnchor constraintEqualToAnchor:%s.bottomAnchor constant:12]" % (child, parent)
    assert pat in blk, "missing top constraint: %s" % pat
print("top constraints ok")
PY

echo "[2/3] Checking the stale schedule<-riskCooldown constraint is gone..."
if grep -Fq '[schedule.topAnchor constraintEqualToAnchor:riskCooldown.bottomAnchor' "$entry"; then
    echo "FAIL: schedule still pinned to riskCooldown" >&2
    exit 1
fi

echo "[3/3] Checking the changelog mentions the layout fix..."
grep -Fq '【设置页排版修复】' "$entry"

echo "All settings layout checks passed successfully!"
