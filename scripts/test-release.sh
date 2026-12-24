#!/bin/bash
# Checks release.sh in a throwaway repository, with stand-ins for GitHub, swift, defaults and the DMG build. Changes nothing real.
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/release.sh
box=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$box"' EXIT
export BOX=$box PATH="$box/bin:$PATH" GIT_CONFIG_GLOBAL=$box/gitconfig
git config --file "$box/gitconfig" user.name Test; git config --file "$box/gitconfig" user.email test@example.com
git config --file "$box/gitconfig" init.defaultBranch main
mkdir "$box/bin"
cat >"$box/bin/gh" <<'GH'
#!/bin/bash
set -euo pipefail
[ "$1 $2" = "release create" ]; [ -z "${UPLOAD_FAILS:-}" ]
cp "$4" "$BOX/$3.dmg"; git -C "$BOX/origin" tag "$3" "$6"
tag=$3; echo "$7 $9" >"$BOX/$tag.kind"; while [ "$1" != --notes ]; do shift; done; echo "$2" >"$BOX/$tag.notes"
GH
printf '#!/bin/bash\n[ -z "${TESTS_FAIL:-}" ]\n' >"$box/bin/swift"; printf '#!/bin/bash\n' >"$box/bin/defaults"; chmod +x "$box"/bin/*
git init -q --bare "$box/origin"; git init -q "$box/work"; cd "$box/work"; mkdir scripts
printf '#!/bin/bash\nmkdir -p build; echo "$VERSION" >build/Jogwheel.dmg\n' >scripts/dmg.sh; chmod +x scripts/dmg.sh; cp "$(dirname "$script")/test.sh" scripts/
change() { echo "$1" >file; git add -A; git commit -qm "$1"; git push -q origin main; }
git remote add origin "$box/origin"; change one
trap 'cat "$box/out"' ERR
release() { bash "$script" "$@" >"$box/out" 2>&1; }
check() { if ! eval "$2"; then echo "FAILED: $1"; cat "$box/out"; exit 1; fi; echo "ok: $1"; }

! release small <<<"- First"; ! release big <<<"- First"; ! release 1.0 <<<"- First"
check "nothing goes out before releases have started" 'grep -q "haven.t started" "$box/out" && [ -z "$(git -C "$box/origin" tag)" ]'
release 0.1 <<<"- First"
check "the first version is 0.1, marked as alpha" '[ "$(cat "$box/v0.1.dmg")" = 0.1 ] && grep -q "First" "$box/v0.1.notes" && [ "$(cat "$box/v0.1.kind")" = "--prerelease Jogwheel 0.1 alpha" ]'
! release small <<<"- Again"
check "nothing new means no version" 'grep -q "nothing new" "$box/out" && [ ! -e "$box/v0.2.dmg" ]'
change two; ! TESTS_FAIL=1 release small <<<"- Second"
check "failing tests publish nothing" 'grep -q "the tests failed" "$box/out" && [ ! -e "$box/v0.2.dmg" ]'
! UPLOAD_FAILS=1 release small <<<"- Second"; ! release small </dev/null
check "a missing changelog publishes nothing" 'grep -q "changelog is missing" "$box/out" && [ ! -e "$box/v0.2.dmg" ]'
release; check "without a size it only shows what changed" 'grep -q "small makes 0.2" "$box/out" && [ ! -e "$box/v0.2.dmg" ]'
! release big <<<"- Second"; ! release 0.1 <<<"- Second"
check "a big change can't end the alpha" 'grep -q "Still in alpha" "$box/out" && [ ! -e "$box/v1.0.dmg" ]'
release small <<<"- Second"; check "after a failure the same version still works" '[ -e "$box/v0.2.dmg" ]'
git -C "$box/origin" tag v0.9 main; change three; release small <<<"- Third"
check "0.10 follows 0.9" '[ -e "$box/v0.10.dmg" ]'
release 1.0 <<<"- Out of alpha"
check "1.0 ends the alpha, even without a new change" '[ "$(cat "$box/v1.0.kind")" = "--latest Jogwheel 1.0" ]'
change four; ! release 1.0 <<<"- x"; release small <<<"- Fourth"; change five; release big <<<"- Fifth"
check "then small makes 1.1 and big makes 2.0" '[ -e "$box/v1.1.dmg" ] && [ -e "$box/v2.0.dmg" ]'
check "no temporary folder is left" '[ "$(git worktree list | wc -l)" -eq 1 ]'
echo "All passed."
