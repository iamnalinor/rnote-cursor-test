#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")" && pwd)
export CURSOR_PATCH="$root/cursor.patch"
source "$root/versions.env"
export RNOTE_VERSION RNOTE_COMMIT
stage=${1:---all}
case "$stage" in
  --check|--all) work=$(mktemp -d /tmp/rn.XXXXXXXX) ;;
  --deps|--compile|--package) work="${RUNNER_TEMP:?}/rnote-ci" ;;
  *) exit 2 ;;
esac
export DIR_ARTIFACT="$work/output"
mkdir -p "$DIR_ARTIFACT"
cd "$work"
if [[ "$stage" != --package ]]; then
if [[ ! -d packaging/.git ]]; then
  git clone -q --no-checkout https://gitlab.com/dehesselle/rnote_macos.git packaging
fi
cd packaging
git checkout -q --detach "$pack"
git restore 210-rnote_build.sh
git submodule update --init --recursive
python3 - <<'PY'
from pathlib import Path
p=Path('210-rnote_build.sh')
s=p.read_text()
key='git -C "$RNOTE_SRC_DIR" submodule update --init --recursive'
assert s.count(key)==1
p.write_text(s.replace(key,key+"""
test "$(git -C "$RNOTE_SRC_DIR" rev-parse HEAD)" = "$RNOTE_COMMIT" || exit 1
git -C "$RNOTE_SRC_DIR" apply --check "$CURSOR_PATCH" || exit 1
git -C "$RNOTE_SRC_DIR" apply "$CURSOR_PATCH" || exit 1
"""))
PY
bash -n 210-rnote_build.sh
else
  cd packaging
fi
if [[ ${1:-} == --check ]]; then
  git clone -q --depth 1 -b "$RNOTE_VERSION" https://github.com/flxzt/rnote.git source
  export RNOTE_SRC_DIR="$PWD/source"
  sed -n '/^test .*RNOTE_COMMIT/,/^git .* apply "\$CURSOR_PATCH"/p' 210-rnote_build.sh | bash -e
  git -C source diff --check
  python3 - <<'PY'
from pathlib import Path
lines=Path("source/crates/rnote-ui/src/canvas/mod.rs").read_text().splitlines()
calls=[i for i,line in enumerate(lines) if '.set_cursor(' in line]
assert len(calls)==8 and all(lines[i-1].strip()=='#[cfg(not(target_os = "macos"))]' for i in calls)
print('Verified all 8 cursor calls, source pin and packaging hook.')
PY
  exit
fi
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 1
export DIR_WORK=/Users/Shared/work

if [[ -n ${GITHUB_ACTIONS:-} ]]; then
export CI_PROJECT_NAME=rnote-cursor-test CI_PROJECT_URL="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" CI_COMMIT_BRANCH="$GITHUB_REF_NAME" CI_COMMIT_SHA="$GITHUB_SHA"
export CI_JOB_URL="$CI_PROJECT_URL/actions/runs/$GITHUB_RUN_ID" CI_PIPELINE_URL="$CI_PROJECT_URL/actions/runs/$GITHUB_RUN_ID"
fi
export RNOTE_BUILD=${GITHUB_RUN_NUMBER:-1}
if [[ "$stage" == --deps || "$stage" == --all ]]; then
  if [[ -e "$DIR_WORK/jhb-1.7" ]]; then echo "Refusing to overwrite an existing JHB toolchain"; exit 1; fi
  ./110-bootstrap_jhb.sh
  ./120-build_gtk4.sh
  ./130-build_rnotedeps.sh
  [[ "$stage" == --all ]] || exit 0
fi
if [[ "$stage" == --compile || "$stage" == --all ]]; then
  test -x "$DIR_WORK/jhb-1.7/bin/cargo"
  ./210-rnote_build.sh
  [[ "$stage" == --all ]] || exit 0
fi
./220-rnote_package.sh
cd "$DIR_ARTIFACT"
app=Rnote.app
exe=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")
ditto -c -k --keepParent "$app" "$root/unsigned-intermediate.zip"
lipo "$app/Contents/MacOS/$exe" -verify_arch arm64
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
mv "$app" Rnote-Cursor-Test.app
ditto -c -k --keepParent Rnote-Cursor-Test.app "$root/Rnote-Cursor-Test-arm64.zip"
