#!/usr/bin/env bash
# Run the actual key generator and config validator against an isolated directory.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
bin=$(command -v sing-box)
sed -e "s|^SINGBOX=.*|SINGBOX=\"$bin\"|" \
    -e "s|^CONF_DIR=.*|CONF_DIR=\"$stage/conf\"|" \
    -e "s|^UNIT=.*|UNIT=\"$stage/unit\"|" \
    -e '/^install_singbox$/i\
systemctl() { [[ $1 != is-active || ${FAIL_START:-0} == 0 ]]; }\
open_firewall() { :; }
' Sources/CursorFastProxy/Resources/bootstrap-vps.sh > "$stage/setup"
cd "$stage"
bash setup > first
bash setup > same
cmp first same
FASTPROXY_ROTATE=1 bash setup > second
for field in UUID PUBLIC_KEY SHORT_ID; do
  [[ $(grep "^$field=" first) != "$(grep "^$field=" second)" ]]
done
! grep -q PRIVATE_KEY second || exit 1
cp conf/config.json original
cp conf/keys.env keys
if FASTPROXY_ROTATE=1 FAIL_START=1 bash setup > failed 2>/dev/null; then exit 1; fi
cmp conf/keys.env keys
cmp conf/config.json original
echo "Rotation and recovery OK"
