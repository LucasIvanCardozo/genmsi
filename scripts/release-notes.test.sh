#!/usr/bin/env bash
# The test of `scripts/release-notes.sh`: the body of a release, built from a
# folder of fake files, says what it has to say.
#
#   scripts/release-notes.test.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
script="$here/release-notes.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
check() {
  local what="$1"; shift
  if "$@"; then echo "ok   $what"; else echo "FAIL $what" >&2; failures=$((failures + 1)); fi
}
has() { grep -qF -- "$1" "$work/notas.md"; }
count() { grep -cF -- "$1" "$work/notas.md" || true; }

# One file of each kind, and one the script does not know.
mkdir "$work/files"
for name in \
  GenMSI_9.9.9_x64-setup.exe GenMSI_9.9.9_x64_en-US.msi GenMSI_9.9.9_universal.dmg \
  GenMSI_9.9.9_amd64.deb GenMSI_9.9.9_arm64.deb GenMSI-9.9.9-1.x86_64.rpm \
  GenMSI-9.9.9-1.aarch64.rpm genmsi-9.9.9-1-x86_64.pkg.tar.zst GenMSI_9.9.9.flatpak \
  GenMSI_9.9.9-linux-x86_64.tar.gz PKGBUILD SRCINFO raro.bin; do
  head -c 2048 /dev/urandom > "$work/files/$name"
done
(cd "$work/files" && sha256sum -- ./* > "$work/SHA256SUMS")

# A tag nobody wrote news for, with the previous tag given: the news come from
# the commits of the range, which the test does not control, so it only
# checks that the section and the link of the comparison are there.
"$script" v9.9.9 "$work/files" "$work/SHA256SUMS" dueno/repo v0.0.0-no-existe \
  > "$work/notas.md" 2> "$work/err" || true

check "the version is in the title" has "# GenMSI 9.9.9"
check "the news have their section" has "## Novedades"
check "the comparison links the two tags" has "https://github.com/dueno/repo/compare/v0.0.0-no-existe...v9.9.9"
check "Windows, then macOS, then Linux" bash -c \
  "[ \$(grep -n 'setup.exe\`\\]' '$work/notas.md' | cut -d: -f1) -lt \$(grep -n 'universal.dmg\`\\]' '$work/notas.md' | cut -d: -f1) ] && [ \$(grep -n 'universal.dmg\`\\]' '$work/notas.md' | cut -d: -f1) -lt \$(grep -n 'amd64.deb\`\\]' '$work/notas.md' | cut -d: -f1) ]"
check "an unknown file is listed apart" has "| Otro archivo |"
check "the first-run notes are there" has "> [!NOTE]"

for f in "$work"/files/*; do
  name="$(basename "$f")"
  sum="$(sha256sum "$f" | cut -d' ' -f1)"
  check "$name is linked once" test "$(count "](https://github.com/dueno/repo/releases/download/v9.9.9/$name)")" -eq 1
  check "$name has its sum, without ./" has "$sum  $name"
done

check "the deb of x86_64 comes before the rpm of ARM" bash -c \
  "[ \$(grep -n 'amd64.deb\`\\]' '$work/notas.md' | cut -d: -f1) -lt \$(grep -n 'aarch64.rpm\`\\]' '$work/notas.md' | cut -d: -f1) ]"
check "the portable one is the last of Linux" bash -c \
  "grep -E '^\\| ' '$work/notas.md' | grep -v '^| Sistema' | grep -v -- '---' | sed -n '10p' | grep -q 'linux-x86_64.tar.gz'"

# The wrong number of arguments says how it is used, and fails with 2.
set +e
"$script" v9.9.9 > "$work/out" 2> "$work/err"
code=$?
set -e
check "wrong arguments exit with 2" test "$code" -eq 2
check "wrong arguments print the usage" grep -q '^uso: ' "$work/err"
check "wrong arguments print nothing on stdout" test ! -s "$work/out"

# A folder that does not exist fails with 1 and names it.
set +e
"$script" v9.9.9 "$work/nada" "$work/SHA256SUMS" dueno/repo > "$work/out" 2> "$work/err"
code=$?
set -e
check "a missing folder exits with 1" test "$code" -eq 1
check "a missing folder is named" grep -qF "$work/nada" "$work/err"

if [ "$failures" -gt 0 ]; then
  echo "$failures checks failed" >&2
  exit 1
fi
echo "all checks passed"
