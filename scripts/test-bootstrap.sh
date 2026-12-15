#!/bin/bash
# Server bootstrap test. Refuses to run on the host Mac.
set -euo pipefail

if [[ "${CURSOR_FAST_PROXY_DOCKER:-}" != "1" ]]; then
  echo "Этот тест запускается только в Docker: scripts/test-in-docker.sh" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/Sources/CursorFastProxy/Resources/bootstrap-vps.sh"
[[ -f "$SCRIPT" ]]

if grep -E 'systemctl[[:space:]]+restart[[:space:]]+ssh|systemctl[[:space:]]+reload[[:space:]]+ssh' "$SCRIPT"; then
  echo "скрипт трогает ssh" >&2
  exit 1
fi

mkdir -p /etc/amnezia /tmp/bin /usr/local/bin
printf 'MARKER\n' > /etc/amnezia/awg0.conf
cp /etc/amnezia/awg0.conf /tmp/amnezia-before

cat > /usr/local/bin/sing-box <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> /tmp/sing-box-args.log
if [[ "$1" == "generate" ]]; then
  printf '%s\n' "$2" >> /tmp/sing-box-generate.log
  case "$2" in
    uuid) printf '%s\n' "11111111-1111-4111-8111-111111111111" ;;
    reality-keypair)
      printf '%s\n' "PrivateKey: PRIVATEKEYPRIVATEKEYPRIVATEKEY12"
      printf '%s\n' "PublicKey: PUBLICKEYPUBLICKEYPUBLICKEY12abcd"
      ;;
    rand) printf '%s\n' "abcdef1234567890" ;;
  esac
  exit 0
fi
exit 0
EOF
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
chmod 755 /usr/local/bin/sing-box /tmp/bin/systemctl /tmp/bin/ufw
export PATH="/tmp/bin:/usr/local/bin:/usr/bin:/bin"

touch /tmp/ufw-active
bash "$SCRIPT" > /tmp/bootstrap-out.txt

grep -q 'UUID=11111111-1111-4111-8111-111111111111' /tmp/bootstrap-out.txt
grep -q 'PUBLIC_KEY=PUBLICKEYPUBLICKEYPUBLICKEY12abcd' /tmp/bootstrap-out.txt
grep -q 'SHORT_ID=abcdef1234567890' /tmp/bootstrap-out.txt
if grep -q 'PRIVATE' /tmp/bootstrap-out.txt; then
  echo "private key попал в stdout" >&2
  exit 1
fi

[[ "$(stat -c %a /etc/sing-box-cursor/keys.env)" == "600" ]]
[[ "$(stat -c %a /etc/sing-box-cursor/config.json)" == "600" ]]
grep -q '"listen_port": 8443' /etc/sing-box-cursor/config.json
grep -q 'www.cloudflare.com' /etc/sing-box-cursor/config.json
grep -q 'xtls-rprx-vision' /etc/sing-box-cursor/config.json
if grep -q '"listen_port": 443' /etc/sing-box-cursor/config.json; then
  echo "sidecar слушает 443" >&2
  exit 1
fi
if grep -q 'tun' /etc/sing-box-cursor/config.json; then
  echo "в серверном конфиге есть tun" >&2
  exit 1
fi
grep -q 'enable sing-box-cursor' /tmp/systemctl.log
grep -q 'restart sing-box-cursor' /tmp/systemctl.log
grep -q 'is-active --quiet sing-box-cursor' /tmp/systemctl.log
if grep -q 'enable --now' /tmp/systemctl.log; then
  echo "enable --now не перечитывает уже запущенный сервис" >&2
  exit 1
fi
grep -q 'allow 8443/tcp' /tmp/ufw.log
if grep -E 'allow (22|443)' /tmp/ufw.log; then
  echo "ufw открыл лишний порт" >&2
  exit 1
fi
cmp /etc/amnezia/awg0.conf /tmp/amnezia-before

generates_before="$(wc -l < /tmp/sing-box-generate.log)"
: > /tmp/ufw.log
rm -f /tmp/ufw-active
bash "$SCRIPT" > /tmp/bootstrap-out-2.txt
generates_after="$(wc -l < /tmp/sing-box-generate.log)"
[[ "$generates_before" == "$generates_after" ]]
grep -q 'UUID=11111111-1111-4111-8111-111111111111' /tmp/bootstrap-out-2.txt
if grep -q 'allow ' /tmp/ufw.log; then
  echo "ufw allow при выключенном firewall" >&2
  exit 1
fi
cmp /etc/amnezia/awg0.conf /tmp/amnezia-before
echo "bootstrap ok"
