#!/bin/bash
# Server teardown test. Refuses to run on the host Mac.
set -euo pipefail

if [[ "${CURSOR_FAST_PROXY_DOCKER:-}" != "1" ]]; then
  echo "Этот тест запускается только в Docker: scripts/test-in-docker.sh" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/Sources/CursorFastProxy/Resources/teardown-vps.sh"
[[ -f "$SCRIPT" ]]

if grep -E 'systemctl[[:space:]]+restart[[:space:]]+ssh|systemctl[[:space:]]+reload[[:space:]]+ssh|amnezia|/usr/local/bin/sing-box' "$SCRIPT"; then
  echo "teardown трогает ssh, amnezia или бинарь sing-box" >&2
  exit 1
fi

mkdir -p /etc/amnezia /etc/sing-box-cursor /etc/systemd/system /usr/local/bin /tmp/bin
printf 'MARKER\n' > /etc/amnezia/awg0.conf
cp /etc/amnezia/awg0.conf /tmp/amnezia-before
printf 'SECRET\n' > /etc/sing-box-cursor/keys.env
printf '{}\n' > /etc/sing-box-cursor/config.json
printf 'unit\n' > /etc/systemd/system/sing-box-cursor.service
printf 'binary\n' > /usr/local/bin/sing-box

cat > /tmp/bin/systemctl <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> /tmp/systemctl.log
exit 0
EOF
cat > /tmp/bin/ufw <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> /tmp/ufw.log
if [[ "$1" == "status" ]]; then
  if [[ -f /tmp/ufw-active ]]; then
    printf '%s\n' "Status: active"
  else
    printf '%s\n' "Status: inactive"
  fi
fi
exit 0
EOF
chmod 755 /tmp/bin/systemctl /tmp/bin/ufw
export PATH="/tmp/bin:/usr/bin:/bin"

touch /tmp/ufw-active
: > /tmp/systemctl.log
: > /tmp/ufw.log
bash "$SCRIPT"

[[ ! -e /etc/sing-box-cursor ]]
[[ ! -e /etc/systemd/system/sing-box-cursor.service ]]
[[ "$(cat /usr/local/bin/sing-box)" == "binary" ]]
cmp /etc/amnezia/awg0.conf /tmp/amnezia-before
grep -q 'disable --now sing-box-cursor' /tmp/systemctl.log
grep -q 'daemon-reload' /tmp/systemctl.log
grep -q 'delete allow 8443/tcp' /tmp/ufw.log

rm -f /tmp/ufw-active
: > /tmp/ufw.log
bash "$SCRIPT"
if grep -q 'delete allow' /tmp/ufw.log; then
  echo "ufw delete при выключенном firewall" >&2
  exit 1
fi
cmp /etc/amnezia/awg0.conf /tmp/amnezia-before
echo "teardown ok"
