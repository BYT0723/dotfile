#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
BASE_DIR="${NEBULA_CERT_DIR:-$SCRIPT_DIR}"
[[ -d "$BASE_DIR" ]] || { printf 'error: cert dir not found: %s\n' "$BASE_DIR" >&2; exit 1; }
BASE_DIR=$(cd -- "$BASE_DIR" && pwd -P)

CA_NAME="${CA_NAME:-Nebula Network}"
CA_DURATION="${CA_DURATION:-8760h}"
LIGHTHOUSE_ENDPOINT="${LIGHTHOUSE_ENDPOINT:-77.73.8.18:4242}"
CA_CRT="$BASE_DIR/ca.crt"
CA_KEY="$BASE_DIR/ca.key"
TMP_DIR=""

usage() {
  cat <<'EOF'
Usage: nebula-certs.sh <command> [args]

Commands:
  add <node> [cidr]   Add a node with an inline-cert config-<node>.yaml; auto-assign next free IP
  renew [node...]     Renew CA + every node (no args), or only listed node configs

Node certificates/keys live only inside config-<node>.yaml; ca.crt and ca.key are kept for issuing.
Lighthouse endpoint defaults to 77.73.8.18:4242 (override: LIGHTHOUSE_ENDPOINT).
CA duration defaults to 8760h (override: CA_DURATION).
Set NEBULA_CERT_DIR to override the cert directory.
EOF
}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
cleanup() { if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then rm -rf "$TMP_DIR"; fi; }
trap cleanup EXIT

make_tmp() {
  [[ -z "$TMP_DIR" ]] || return 0
  TMP_DIR=$(mktemp -d "$BASE_DIR/.nebula-certs.XXXXXX")
}

validate_node_name() {
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "invalid node name: $1"
  [[ "$1" != "ca" && "$1" != "ca-new" ]] || die "reserved node name: $1"
}

config_is_inline() { # node
  [[ -f "$BASE_DIR/config-$1.yaml" ]] \
    && grep -q '^  cert: |$' "$BASE_DIR/config-$1.yaml" \
    && grep -q '^  key: |$' "$BASE_DIR/config-$1.yaml"
}

discover_nodes() {
  local f n
  for f in "$BASE_DIR"/config-*.yaml; do
    [[ -e "$f" ]] || continue
    n=$(basename "$f" .yaml)
    n=${n#config-}
    config_is_inline "$n" || continue
    printf '%s\n' "$n"
  done
}

config_block() { # config_path field
  awk -v field="$2" '
    /^pki:/ { inpki = 1; next }
    /^[^[:space:]]/ { inpki = 0 }
    inpki && index($0, "  " field ": |") == 1 { grab = 1; next }
    grab && /^    / { sub(/^    /, ""); print; next }
    grab { grab = 0 }
  ' "$1"
}

cert_network() { # crt_path
  nebula-cert print -path "$1" 2>/dev/null \
    | sed -n 's/^[[:space:]]*"\([0-9][0-9.]*\/[0-9][0-9]*\)",*$/\1/p' \
    | head -n 1
}

network_ip() { printf '%s\n' "${1%/*}"; }

extract_last_cert() { # bundle_path
  awk '
    /-----BEGIN NEBULA CERTIFICATE/ { buf = "" }
    { buf = buf $0 "\n" }
    /-----END NEBULA CERTIFICATE/ { last = buf }
    END { printf "%s", last }
  ' "$1"
}

current_ca_cert() {
  local out
  make_tmp
  out="$TMP_DIR/current-ca.crt"
  extract_last_cert "$CA_CRT" > "$out"
  [[ -s "$out" ]] || die "no CA certificate found in $CA_CRT"
  printf '%s\n' "$out"
}

require_ca() {
  [[ -f "$CA_CRT" ]] || die "missing $CA_CRT"
  [[ -f "$CA_KEY" ]] || die "missing $CA_KEY"
}

node_network() { # node
  local node="$1" cert_file
  make_tmp
  cert_file="$TMP_DIR/$node.existing.crt"
  config_block "$BASE_DIR/config-$node.yaml" cert > "$cert_file"
  [[ -s "$cert_file" ]] || return 1
  cert_network "$cert_file"
}

network_in_use() { # cidr
  local wanted node existing
  wanted=$(network_ip "$1")
  for node in $(discover_nodes); do
    existing=$(node_network "$node") || continue
    [[ "$(network_ip "$existing")" == "$wanted" ]] && return 0
  done
  return 1
}

next_network() { # node name
  local node="$1" used=" " n net ip octet
  for n in $(discover_nodes); do
    net=$(node_network "$n") || continue
    ip=$(network_ip "$net")
    if [[ "$ip" =~ ^192\.168\.100\.([0-9]+)$ ]]; then
      used+="${BASH_REMATCH[1]} "
    fi
  done
  if [[ "$node" == "lighthouse" && "$used" != *" 1 "* ]]; then
    printf '192.168.100.1/24\n'
    return 0
  fi
  for ((octet = 2; octet <= 254; octet++)); do
    if [[ "$used" != *" $octet "* ]]; then
      printf '192.168.100.%s/24\n' "$octet"
      return 0
    fi
  done
  die "no free IP address left in 192.168.100.0/24"
}

sign_node() { # node outdir ca_crt ca_key verify_ca network
  local node="$1" outdir="$2" ca_crt="$3" ca_key="$4" verify_ca="$5" network="$6"
  nebula-cert sign \
    -ca-crt "$ca_crt" -ca-key "$ca_key" \
    -name "$node" -networks "$network" \
    -out-crt "$outdir/$node.crt" -out-key "$outdir/$node.key" \
    || die "failed to sign certificate for $node"
  nebula-cert verify -ca "$verify_ca" -crt "$outdir/$node.crt" >/dev/null \
    || die "new certificate for $node failed verification (is the CA expired?)"
}

backup_files() {
  local base dir i=1 f
  mkdir -p "$BASE_DIR/backups"
  chmod 700 "$BASE_DIR/backups"
  base="$BASE_DIR/backups/$(date +%Y%m%d-%H%M%S)"
  dir="$base"
  while [[ -e "$dir" ]]; do
    dir="${base}-${i}"
    i=$((i + 1))
  done
  mkdir -m 700 "$dir"
  for f in "$@"; do
    if [[ -e "$f" ]]; then cp -p "$f" "$dir/"; fi
  done
  printf '%s\n' "$dir"
}

lighthouse_overlay_ip() {
  local net cert_file
  if config_is_inline lighthouse; then
    make_tmp
    cert_file="$TMP_DIR/lighthouse-lookup.crt"
    config_block "$BASE_DIR/config-lighthouse.yaml" cert > "$cert_file"
    net=$(cert_network "$cert_file") || true
    if [[ -n "$net" ]]; then
      network_ip "$net"
      return 0
    fi
  fi
  printf '192.168.100.1\n'
}

indent_pem() { sed 's/^/    /' "$1"; }

append_pki() { # out cert key
  {
    printf 'pki:\n  ca: |\n'
    indent_pem "$CA_CRT"
    printf '  cert: |\n'
    indent_pem "$2"
    printf '  key: |\n'
    indent_pem "$3"
  } >> "$1"
}

write_node_config() { # node cert key
  local node="$1" cert="$2" key="$3" out lh_ip
  lh_ip=$(lighthouse_overlay_ip)
  make_tmp
  out="$TMP_DIR/config-$node.yaml"
  {
    printf '# Generated by nebula-certs.sh for node %s.\n' "$node"
    printf '# Import in Mobile Nebula via Add Site -> From file, or run with nebula -config.\n'
    printf '# Contains the private key; keep this file private (mode 0600). Never share ca.key.\n'
  } > "$out"
  append_pki "$out" "$cert" "$key"
  cat >> "$out" <<EOF
static_host_map:
  "${lh_ip}": ["${LIGHTHOUSE_ENDPOINT}"]
lighthouse:
  am_lighthouse: false
  interval: 60
  hosts:
    - "${lh_ip}"
listen:
  host: 0.0.0.0
  port: 0
punchy:
  punch: true
  respond: true
tun:
  mtu: 1300
logging:
  level: info
  format: text
firewall:
  conntrack:
    tcp_timeout: 12m
    udp_timeout: 3m
    default_timeout: 10m
  outbound:
    - port: any
      proto: any
      host: any
  inbound:
    - port: any
      proto: any
      host: any
EOF
  chmod 600 "$out"
  mv -f "$out" "$BASE_DIR/config-$node.yaml"
}

write_lighthouse_config() { # node cert key
  local node="$1" cert="$2" key="$3" out
  make_tmp
  out="$TMP_DIR/config-$node.yaml"
  {
    printf '# Generated by nebula-certs.sh for lighthouse %s.\n' "$node"
    printf '# Contains the private key; keep this file private (mode 0600). Never share ca.key.\n'
  } > "$out"
  append_pki "$out" "$cert" "$key"
  cat >> "$out" <<'EOF'
lighthouse:
  am_lighthouse: true
listen:
  host: 0.0.0.0
  port: 4242
punchy:
  punch: true
  respond: true
tun:
  dev: nebula1
  mtu: 1300
logging:
  level: info
  format: text
firewall:
  conntrack:
    tcp_timeout: 12m
    udp_timeout: 3m
    default_timeout: 10m
  outbound:
    - port: any
      proto: any
      host: any
  inbound:
    - port: any
      proto: any
      host: any
EOF
  chmod 600 "$out"
  mv -f "$out" "$BASE_DIR/config-$node.yaml"
}

update_config_pki() { # node cert key (preserves everything outside pki:)
  local node="$1" cert="$2" key="$3" cfg out
  cfg="$BASE_DIR/config-$node.yaml"
  [[ -f "$cfg" ]] || die "missing $cfg"
  make_tmp
  out="$TMP_DIR/update-config-$node.yaml"
  awk -v ca="$CA_CRT" -v cert="$cert" -v key="$key" '
    function emit_pki(   line) {
      print "pki:"
      print "  ca: |"
      while ((getline line < ca) > 0) print "    " line
      close(ca)
      print "  cert: |"
      while ((getline line < cert) > 0) print "    " line
      close(cert)
      print "  key: |"
      while ((getline line < key) > 0) print "    " line
      close(key)
    }
    /^pki:[[:space:]]*$/ {
      emit_pki()
      found = 1
      inpki = 1
      next
    }
    inpki && /^[[:space:]]+[^[:space:]]/ { next }
    inpki && /^[[:space:]]*$/ { inpki = 0; print ""; next }
    inpki { inpki = 0 }
    { print }
    END { if (!found) exit 1 }
  ' "$cfg" > "$out" || die "failed to update pki block in config-$node.yaml"
  chmod 600 "$out"
  mv -f "$out" "$cfg"
}

cmd_add() {
  local node="${1:-}" cidr="${2:-}" ca_cert network
  [[ -n "$node" ]] || die "add requires a node name"
  [[ $# -le 2 ]] || die "add takes a node name and an optional CIDR"
  validate_node_name "$node"
  config_is_inline "$node" && die "$node already exists; use renew $node to refresh it"
  require_ca
  make_tmp
  if [[ -n "$cidr" ]]; then
    network_in_use "$cidr" && die "IP already in use: $cidr"
    network="$cidr"
  else
    network=$(next_network "$node")
  fi
  ca_cert=$(current_ca_cert)
  sign_node "$node" "$TMP_DIR" "$ca_cert" "$CA_KEY" "$ca_cert" "$network"
  printf 'added %s (%s)\n' "$node" "$network"
  if [[ -f "$BASE_DIR/config-$node.yaml" ]]; then
    update_config_pki "$node" "$TMP_DIR/$node.crt" "$TMP_DIR/$node.key"
    printf 'updated config-%s.yaml (inline pki)\n' "$node"
  elif [[ "$node" == "lighthouse" ]]; then
    write_lighthouse_config "$node" "$TMP_DIR/$node.crt" "$TMP_DIR/$node.key"
    printf 'wrote config-%s.yaml\n' "$node"
  else
    write_node_config "$node" "$TMP_DIR/$node.crt" "$TMP_DIR/$node.key"
    printf 'wrote config-%s.yaml\n' "$node"
  fi
}

cmd_renew_nodes() {
  local node ca_cert network backup_dir
  local -a files=()
  for node in "$@"; do
    validate_node_name "$node"
    config_is_inline "$node" || die "$node not found; run add $node first"
    files+=("$BASE_DIR/config-$node.yaml")
  done
  make_tmp
  ca_cert=$(current_ca_cert)
  for node in "$@"; do
    network=$(node_network "$node") || die "cannot read network for $node"
    sign_node "$node" "$TMP_DIR" "$ca_cert" "$CA_KEY" "$ca_cert" "$network"
  done
  backup_dir=$(backup_files "${files[@]}")
  for node in "$@"; do
    update_config_pki "$node" "$TMP_DIR/$node.crt" "$TMP_DIR/$node.key"
    printf 'renewed %s (%s)\n' "$node" "$(cert_network "$TMP_DIR/$node.crt")"
  done
  printf 'backup: %s\n' "$backup_dir"
}

cmd_renew_all() {
  local node network backup_dir
  local -a targets=() files=("$CA_CRT" "$CA_KEY")
  mapfile -t targets < <(discover_nodes)
  [[ ${#targets[@]} -gt 0 ]] || die "no nodes found; run add <node> first"
  for node in "${targets[@]}"; do
    files+=("$BASE_DIR/config-$node.yaml")
  done
  make_tmp
  nebula-cert ca -name "$CA_NAME" -duration "$CA_DURATION" \
    -out-crt "$TMP_DIR/new-ca.crt" -out-key "$TMP_DIR/new-ca.key" \
    || die "failed to create new CA"
  for node in "${targets[@]}"; do
    network=$(node_network "$node") || die "cannot read network for $node"
    sign_node "$node" "$TMP_DIR" "$TMP_DIR/new-ca.crt" "$TMP_DIR/new-ca.key" \
      "$TMP_DIR/new-ca.crt" "$network"
  done
  extract_last_cert "$CA_CRT" > "$TMP_DIR/old-current-ca.crt"
  [[ -s "$TMP_DIR/old-current-ca.crt" ]] || die "no CA certificate found in $CA_CRT"
  cat "$TMP_DIR/old-current-ca.crt" "$TMP_DIR/new-ca.crt" > "$TMP_DIR/ca-bundle.crt"
  backup_dir=$(backup_files "${files[@]}")
  mv "$TMP_DIR/new-ca.key" "$CA_KEY"
  mv "$TMP_DIR/ca-bundle.crt" "$CA_CRT"
  chmod 600 "$CA_KEY" "$CA_CRT"
  for node in "${targets[@]}"; do
    update_config_pki "$node" "$TMP_DIR/$node.crt" "$TMP_DIR/$node.key"
    printf 'renewed %s (%s)\n' "$node" "$(cert_network "$TMP_DIR/$node.crt")"
  done
  printf 'renewed CA and %d node(s); ca.crt keeps old + new CA in one trust bundle\n' "${#targets[@]}"
  printf 'next: redeploy each updated config-*.yaml (lighthouse: /etc/nebula/config.yml), then reload Nebula\n'
  printf 'backup: %s\n' "$backup_dir"
}

cmd="${1:-}"
if [[ $# -gt 0 ]]; then shift; fi
case "$cmd" in
  add)
    [[ $# -ge 1 && $# -le 2 ]] || die "usage: add <node> [cidr]"
    cmd_add "$@" ;;
  renew)
    if [[ $# -eq 0 ]]; then cmd_renew_all; else cmd_renew_nodes "$@"; fi ;;
  -h|--help)
    usage ;;
  "")
    usage >&2
    exit 1 ;;
  *)
    usage >&2
    die "unknown command: $cmd" ;;
esac
