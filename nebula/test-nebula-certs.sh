#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
cert_script="$script_dir/nebula-certs.sh"
work=$(mktemp -d /tmp/opencode/nebula-certs-test.XXXXXX)
aux=$(mktemp -d /tmp/opencode/nebula-certs-aux.XXXXXX)
trap 'rm -rf "$work" "$aux"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }
run() { NEBULA_CERT_DIR="$work" "$cert_script" "$@"; }
cert_count() { grep -c 'BEGIN NEBULA CERTIFICATE' "$1"; }
fingerprint() { nebula-cert print -path "$1" | sed -n 's/^[[:space:]]*"fingerprint": "\(.*\)",*$/\1/p'; }

# Extract an inline PEM block from config-<node>.yaml.
config_block() {
  awk -v field="$2" '
    /^pki:/ { inpki = 1; next }
    /^[^[:space:]]/ { inpki = 0 }
    inpki && index($0, "  " field ": |") == 1 { grab = 1; next }
    grab && /^    / { sub(/^    /, ""); print; next }
    grab { grab = 0 }
  ' "$1"
}

extract_cert() { # node -> file path in aux
  local node="$1" out="$aux/$node.crt"
  config_block "$work/config-$node.yaml" cert > "$out"
  [[ -s "$out" ]] || fail "config-$node.yaml has no inline cert"
  printf '%s\n' "$out"
}

extract_key() { # node -> file path in aux
  local node="$1" out="$aux/$node.key"
  config_block "$work/config-$node.yaml" key > "$out"
  [[ -s "$out" ]] || fail "config-$node.yaml has no inline key"
  printf '%s\n' "$out"
}

node_fingerprint() { fingerprint "$(extract_cert "$1")"; }

check_config() { # node
  local node="$1" cfg="$work/config-$node.yaml" cert key
  [[ -f "$cfg" ]] || fail "missing config-$node.yaml"
  [[ "$(stat -c '%a' "$cfg")" == "600" ]] || fail "config-$node.yaml should be mode 600"
  [[ "$(config_block "$cfg" ca)" == "$(cat "$work/ca.crt")" ]] \
    || fail "config-$node.yaml inline ca does not match ca.crt"
  cert=$(extract_cert "$node")
  key=$(extract_key "$node")
  [[ -s "$key" ]] || fail "config-$node.yaml inline key is empty"
  nebula-cert verify -ca "$work/ca.crt" -crt "$cert" >/dev/null \
    || fail "config-$node.yaml cert does not verify"
}

extract_current_ca() {
  awk '
    /-----BEGIN NEBULA CERTIFICATE/ { buf = "" }
    { buf = buf $0 "\n" }
    /-----END NEBULA CERTIFICATE/ { last = buf }
    END { printf "%s", last }
  ' "$work/ca.crt"
}

# Fresh CA for the sandbox.
nebula-cert ca -name "Nebula Network" -out-crt "$work/ca.crt" -out-key "$work/ca.key" >/dev/null

# add creates a node with an auto-assigned IP and an inline config only.
run add lighthouse >/dev/null || fail "add lighthouse failed"
run add local >/dev/null || fail "add local failed"
run add android >/dev/null || fail "add android failed"
for node in lighthouse local android; do
  check_config "$node"
done
grep -q '^  am_lighthouse: true$' "$work/config-lighthouse.yaml" || fail "lighthouse config lost am_lighthouse"
nebula-cert print -path "$(extract_cert lighthouse)" | grep -q '"192.168.100.1/24"' || fail "lighthouse IP mismatch"
nebula-cert print -path "$(extract_cert local)" | grep -q '"192.168.100.2/24"' || fail "local IP mismatch"
nebula-cert print -path "$(extract_cert android)" | grep -q '"192.168.100.3/24"' || fail "android IP mismatch"
for node in lighthouse local android; do
  nebula -test -config "$work/config-$node.yaml" >/dev/null 2>&1 || fail "config-$node.yaml failed nebula -test"
done
[[ -z "$(find "$work" -maxdepth 1 -name '*.crt' ! -name ca.crt -print -quit)" ]] || fail "node .crt files should not exist"
[[ -z "$(find "$work" -maxdepth 1 -name '*.key' ! -name ca.key -print -quit)" ]] || fail "node .key files should not exist"
pass "add"

# add allocates the next free IP, accepts an explicit CIDR, and rejects bad input.
run add extra >/dev/null || fail "add extra failed"
nebula-cert print -path "$(extract_cert extra)" | grep -q '"192.168.100.4/24"' || fail "next free IP mismatch"
check_config extra
run add custom 192.168.100.50/24 >/dev/null || fail "add with explicit CIDR failed"
nebula-cert print -path "$(extract_cert custom)" | grep -q '"192.168.100.50/24"' || fail "explicit CIDR mismatch"
check_config custom
if run add local >/dev/null 2>&1; then fail "duplicate add was accepted"; fi
if run add 'bad/name' >/dev/null 2>&1; then fail "invalid node name was accepted"; fi
pass "add auto-IP and validation"

# renew <node> re-signs only that node, backs up its old config, and updates inline blocks.
old_local_fp=$(node_fingerprint local)
old_lighthouse_fp=$(node_fingerprint lighthouse)
run renew local >/dev/null || fail "renew local failed"
new_local_fp=$(node_fingerprint local)
[[ "$new_local_fp" != "$old_local_fp" ]] || fail "renew did not replace local cert"
[[ "$(node_fingerprint lighthouse)" == "$old_lighthouse_fp" ]] || fail "renew touched lighthouse"
nebula-cert print -path "$(extract_cert local)" | grep -q '"192.168.100.2/24"' || fail "renew changed local network"
check_config local
[[ -n "$(find "$work/backups" -name config-local.yaml -print -quit)" ]] || fail "renew did not backup old config"
[[ -z "$(find "$work/backups" -name local.crt -print -quit)" ]] || fail "renew backed up redundant crt files"
pass "renew node"

# renew with no args rotates the CA and re-signs every node in one step.
old_ca_fp=$(fingerprint "$work/ca.crt")
run renew >/dev/null || fail "full renew failed"
new_ca_fp=$(fingerprint "$work/ca.crt")
[[ "$new_ca_fp" != "$old_ca_fp" ]] || fail "full renew did not replace CA"
[[ "$(cert_count "$work/ca.crt")" -eq 2 ]] || fail "ca.crt should contain old and new CA"
extract_current_ca > "$aux/current-ca.crt"
for node in lighthouse local android extra custom; do
  check_config "$node"
  nebula-cert verify -ca "$aux/current-ca.crt" -crt "$(extract_cert "$node")" >/dev/null \
    || fail "renewed cert for $node does not verify with new CA"
done
grep -q '^  am_lighthouse: true$' "$work/config-lighthouse.yaml" || fail "full renew overwrote lighthouse config"
[[ -n "$(find "$work/backups" -name ca.crt -print -quit)" ]] || fail "full renew did not backup old CA"
[[ -n "$(find "$work/backups" -name ca.key -print -quit)" ]] || fail "full renew did not backup old CA key"
[[ -n "$(find "$work/backups" -name config-android.yaml -print -quit)" ]] || fail "full renew did not backup node configs"
pass "renew all (rotate CA + re-sign nodes)"

# renew <node> after a full renew must sign with the new CA, not the old bundled CA.
old_android_fp=$(node_fingerprint android)
run renew android >/dev/null || fail "renew android after rotation failed"
[[ "$(node_fingerprint android)" != "$old_android_fp" ]] || fail "post-rotation renew did not replace cert"
nebula-cert verify -ca "$aux/current-ca.crt" -crt "$(extract_cert android)" >/dev/null \
  || fail "post-rotation cert does not verify with current CA"
check_config android
[[ "$(fingerprint "$work/ca.crt")" == "$new_ca_fp" ]] || fail "single-node renew changed CA"
pass "renew node after rotation"

# A second full renew keeps the trust bundle at old+new instead of growing forever.
run renew >/dev/null || fail "second full renew failed"
[[ "$(cert_count "$work/ca.crt")" -eq 2 ]] || fail "trust bundle grew beyond two CAs"
extract_current_ca > "$aux/current-ca.crt"
for node in lighthouse local android extra custom; do
  nebula-cert verify -ca "$aux/current-ca.crt" -crt "$(extract_cert "$node")" >/dev/null \
    || fail "second renewed cert for $node does not verify"
done
pass "second full renew"

# A node added after rotation gets the next free IP and an up-to-date inline config.
run add phone2 >/dev/null || fail "add after rotation failed"
nebula-cert print -path "$(extract_cert phone2)" | grep -q '"192.168.100.5/24"' || fail "post-rotation add IP mismatch"
nebula-cert verify -ca "$aux/current-ca.crt" -crt "$(extract_cert phone2)" >/dev/null \
  || fail "post-rotation node does not verify"
check_config phone2
pass "add after rotation"

# add converts an existing path-based config to inline while preserving non-pki content.
cat > "$work/config-keepme.yaml" <<'EOF'
pki:
  ca: /old/ca.crt
  cert: /old/keepme.crt
  key: /old/keepme.key

# kept marker
lighthouse:
  am_lighthouse: false
EOF
run add keepme >/dev/null || fail "add keepme failed"
grep -q '^# kept marker$' "$work/config-keepme.yaml" || fail "add dropped existing config content"
grep -q '^  ca: |$' "$work/config-keepme.yaml" || fail "add did not convert config to inline"
grep -q '^  cert: |$' "$work/config-keepme.yaml" || fail "add did not inline cert"
grep -q '^  key: |$' "$work/config-keepme.yaml" || fail "add did not inline key"
check_config keepme
pass "add converts path-based config"

[[ -z "$(find "$work" -maxdepth 1 -name '*.crt' ! -name ca.crt -print -quit)" ]] || fail "node .crt files were created"
[[ -z "$(find "$work" -maxdepth 1 -name '*.key' ! -name ca.key -print -quit)" ]] || fail "node .key files were created"
printf 'ALL TESTS PASSED\n'
