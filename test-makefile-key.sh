#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
tmp=$(mktemp -d /tmp/opencode/makefile-key-test.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }

# Valid 148-byte git-crypt key fixture.
key="$tmp/orig.key"
printf '\000GITCRYPTKEY' > "$key"
head -c 136 /dev/zero >> "$key"
b64=$(base64 -w 0 "$key")

# key-export prints the exact base64 string.
mkdir -p "$tmp/home1"
cp "$key" "$tmp/home1/dotfile-crypt.key"
out=$(HOME="$tmp/home1" make -s -f "$repo_dir/Makefile" key-export)
[[ "$out" == "$b64" ]] || fail "key-export output mismatch"
pass "key-export"

# unlock decodes base64, saves mode 600, and invokes git-crypt unlock.
mkdir -p "$tmp/work1" "$tmp/bin" "$tmp/home2"
printf '\000GITCRYPT\0fake' > "$tmp/work1/.secret"
cat > "$tmp/bin/git-crypt" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$tmp/git-crypt.args"
EOF
chmod +x "$tmp/bin/git-crypt"

printf '%s\n' "$b64" | (cd "$tmp/work1" && HOME="$tmp/home2" PATH="$tmp/bin:$PATH" make -s -f "$repo_dir/Makefile" unlock)
cmp -s "$key" "$tmp/home2/dotfile-crypt.key" || fail "unlock decoded key mismatch"
[[ "$(stat -c %a "$tmp/home2/dotfile-crypt.key")" == 600 ]] || fail "unlock key mode not 600"
[[ "$(cat "$tmp/git-crypt.args")" == $'unlock\n'"$tmp/home2/dotfile-crypt.key" ]] || fail "git-crypt not called correctly"
pass "unlock valid base64"

# Invalid input must fail without overwriting an existing key.
mkdir -p "$tmp/work2" "$tmp/home3"
printf '\000GITCRYPT\0fake' > "$tmp/work2/.secret"
printf 'keep' > "$tmp/home3/dotfile-crypt.key"
if printf 'not-base64!!\n' | (cd "$tmp/work2" && HOME="$tmp/home3" PATH="$tmp/bin:$PATH" make -s -f "$repo_dir/Makefile" unlock) >/dev/null 2>&1; then
  fail "invalid base64 accepted"
fi
[[ "$(cat "$tmp/home3/dotfile-crypt.key")" == keep ]] || fail "invalid base64 overwrote key"
pass "unlock rejects invalid base64"

# Valid base64 with wrong decoded content must also fail.
mkdir -p "$tmp/work3" "$tmp/home4"
printf '\000GITCRYPT\0fake' > "$tmp/work3/.secret"
wrong_b64=$(printf 'short' | base64 -w 0)
if printf '%s\n' "$wrong_b64" | (cd "$tmp/work3" && HOME="$tmp/home4" PATH="$tmp/bin:$PATH" make -s -f "$repo_dir/Makefile" unlock) >/dev/null 2>&1; then
  fail "wrong key content accepted"
fi
[[ ! -e "$tmp/home4/dotfile-crypt.key" ]] || fail "wrong key content wrote key"
pass "unlock rejects wrong key content"

# Already decrypted repo skips the prompt and writes no key.
mkdir -p "$tmp/work4" "$tmp/home5"
printf 'plaintext secret' > "$tmp/work4/.secret"
(cd "$tmp/work4" && HOME="$tmp/home5" PATH="$tmp/bin:$PATH" make -s -f "$repo_dir/Makefile" unlock < /dev/null)
[[ ! -e "$tmp/home5/dotfile-crypt.key" ]] || fail "already unlocked wrote key"
pass "unlock skips already decrypted repo"

# check-decrypted rejects real git-crypt ciphertext (leading NUL + GITCRYPT).
mkdir -p "$tmp/work6"
printf '\000GITCRYPT\0fake' > "$tmp/work6/.secret"
if (cd "$tmp/work6" && make -s -f "$repo_dir/Makefile" check-decrypted) >/dev/null 2>&1; then
  fail "check-decrypted accepted ciphertext"
fi
pass "check-decrypted rejects ciphertext"

# check-decrypted accepts plaintext.
mkdir -p "$tmp/work7"
printf 'plaintext secret' > "$tmp/work7/.secret"
(cd "$tmp/work7" && make -s -f "$repo_dir/Makefile" check-decrypted)
pass "check-decrypted accepts plaintext"
