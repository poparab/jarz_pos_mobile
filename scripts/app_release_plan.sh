#!/usr/bin/env bash
# Plans one Jarz Staff / Studio Android release run: full APK, Shorebird patch, or nothing.
# Called by .github/workflows/{staff,studio}-android-distribution.yml (same logic for both
# apps, so the rules cannot drift). Writes step outputs to $GITHUB_OUTPUT.
#
# Why this is not POS's "classify the head commit only" approach: a push can carry several
# commits, and a production dispatch ships everything on main since the last production
# release. A Shorebird patch is only valid when EVERYTHING since the release it patches is
# Dart, so the diff is taken from the commit of the last full APK that was released for this
# environment (found from that run's metadata artifact), not from HEAD~1.
#
# Inputs (environment variables):
#   APP               staff | studio
#   TARGET_ENV        staging | production
#   EVENT             push | workflow_dispatch
#   REQUESTED_TYPE    auto | full_apk | shorebird_patch   (push is always auto)
#   FLAVOR            e.g. staffStaging
#   WORKFLOW_FILE     e.g. staff-android-distribution.yml
#   VERSION_FILE      staff_version.txt for Staff, empty for Studio
#   SHOREBIRD_TOKEN   may be empty
#   GH_TOKEN, REPO    for the gh api calls
#   HEAD_SHA          commit being built
# Outputs: release_type (full_apk|shorebird_patch|none), release_engine (shorebird|flutter|none),
#   shorebird_ready, base_sha, patch_release_version, reason
#
# `bash scripts/app_release_plan.sh --self-test` checks the path classifier.
set -euo pipefail

# Paths a Shorebird patch cannot carry: native code, plugins, assets, versioning, the Shorebird
# config, and this app's own workflow (the build definition). Non-Dart files under lib/ (l10n
# arb etc.) also need a full APK, like POS's classifier; see non_dart_lib.
needs_full_alt() {
  local alt='android/|assets/|pubspec\.(yaml|lock)$|shorebird\.yaml$|l10n\.yaml$|\.env\.(prod|staging)$'
  [ -z "${VERSION_FILE:-}" ] || alt="$alt|${VERSION_FILE//./\\.}\$"
  [ -z "${WORKFLOW_FILE:-}" ] || alt="$alt|\\.github/workflows/${WORKFLOW_FILE//./\\.}\$"
  echo "$alt"
}
needs_full_re() { echo "^($(needs_full_alt))"; }
# Paths whose change can reach the compiled app at all: everything above, plus lib/. Anything
# else (tests, docs, scripts, other apps' workflows) never makes a release by itself.
affecting_re() { echo "^(lib/|$(needs_full_alt))"; }
non_dart_lib() { grep -E '^lib/' | grep -Ev '\.dart$' | grep -Ev '\.md$' || true; }
# Markdown under lib/ (READMEs, notes) is never compiled into the app: it neither affects a build
# nor blocks a patch. A GLOSSARY.md edit there forced Studio 1.0.0+44 to be a full APK (2026-12-12).
drop_lib_docs() { grep -Ev '^lib/.*\.md$' || true; }

if [ "${1:-}" = "--self-test" ]; then
  VERSION_FILE=staff_version.txt
  WORKFLOW_FILE=staff-android-distribution.yml
  fail=0
  check() { # <path> <affecting 0|1> <needs_full 0|1>
    local a=0 f=0
    if printf '%s\n' "$1" | grep -Eq "$(affecting_re)"; then a=1; fi
    if printf '%s\n' "$1" | grep -Eq "$(needs_full_re)"; then f=1; fi
    if [ "$a" != "$2" ] || [ "$f" != "$3" ]; then echo "FAIL $1 affecting=$a(want $2) full=$f(want $3)"; fail=1; fi
  }
  check lib/src/staff/features/home/home_screen.dart 1 0
  check lib/src/core/network/dio_provider.dart 1 0
  check lib/main_staff.dart 1 0
  check android/app/build.gradle.kts 1 1
  check pubspec.lock 1 1
  check pubspec.yaml 1 1
  check assets/logo.png 1 1
  check staff_version.txt 1 1
  check shorebird.yaml 1 1
  check .env.staging 1 1
  check .github/workflows/staff-android-distribution.yml 1 1
  check .github/workflows/studio-android-distribution.yml 0 0
  check .github/workflows/firebase-app-distribution.yml 0 0
  check test/staff/foo_test.dart 0 0
  check scripts/publish_apk.ps1 0 0
  check README.md 0 0
  if [ -z "$(printf 'lib/l10n/app_en.arb\nlib/a.dart\n' | non_dart_lib)" ]; then echo "FAIL non_dart_lib missed the arb"; fail=1; fi
  if [ -n "$(printf 'lib/a.dart\n' | non_dart_lib)" ]; then echo "FAIL non_dart_lib flagged a dart file"; fail=1; fi
  if [ -n "$(printf 'lib/src/studio/README.md\n' | non_dart_lib)" ]; then echo "FAIL non_dart_lib flagged a lib markdown file"; fail=1; fi
  if [ -n "$(printf 'lib/src/studio/core/l10n/GLOSSARY.md\n' | drop_lib_docs)" ]; then echo "FAIL drop_lib_docs kept a lib markdown file"; fail=1; fi
  if [ -z "$(printf 'lib/a.dart\n' | drop_lib_docs)" ]; then echo "FAIL drop_lib_docs dropped a dart file"; fail=1; fi
  if [ "$fail" = 0 ]; then echo "app_release_plan self-test OK"; exit 0; fi
  exit 1
fi

: "${APP:?}" "${TARGET_ENV:?}" "${EVENT:?}" "${FLAVOR:?}" "${WORKFLOW_FILE:?}" "${REPO:?}" "${HEAD_SHA:?}"
REQUESTED_TYPE="${REQUESTED_TYPE:-auto}"
[ "$EVENT" = "push" ] && REQUESTED_TYPE=auto
OUT="${GITHUB_OUTPUT:-/dev/stdout}"

emit() { echo "$1=$2" >> "$OUT"; }
note() { echo "::notice title=Release plan::$*"; }
warn() { echo "::warning title=Release plan::$*"; }
die() { echo "::error title=Release plan::$*"; exit 1; }
csv() { tr '\n' ',' | sed 's/,$//' | cut -c1-300; }

# 1. Is Shorebird usable for this flavor? (app id in shorebird.yaml AND a token)
has_id=false
if [ -f shorebird.yaml ] && grep -Eq "^[[:space:]]+${FLAVOR}:[[:space:]]*[0-9a-fA-F-]{36}" shorebird.yaml; then has_id=true; fi
has_token=false
[ -n "${SHOREBIRD_TOKEN:-}" ] && has_token=true
shorebird_ready=false
if $has_id && $has_token; then shorebird_ready=true; fi
if ! $has_id; then warn "shorebird.yaml has no app id for flavor $FLAVOR: plain Flutter builds, no OTA patches."; fi
if $has_id && ! $has_token; then warn "SHOREBIRD_TOKEN is not set: plain Flutter builds, no OTA patches."; fi

# 2. The last released full APK for this environment: newest successful run whose metadata
#    artifact is still available. Patch runs upload no metadata artifact, so they are skipped.
base_sha=""; base_engine=""; base_release_version=""
meta_prefix="${APP}-${TARGET_ENV}-release-metadata-"
run_rows=$(gh api "repos/${REPO}/actions/workflows/${WORKFLOW_FILE}/runs?branch=main&status=success&per_page=50" \
  --jq ".workflow_runs[] | select(.display_title | contains(\" / ${TARGET_ENV} / \")) | \"\(.id) \(.head_sha)\"" 2>/dev/null || true)
while read -r run_id run_sha; do
  [ -n "${run_id:-}" ] || continue
  art=$(gh api "repos/${REPO}/actions/runs/${run_id}/artifacts" \
    --jq ".artifacts[] | select((.name | startswith(\"${meta_prefix}\")) and (.expired | not)) | .name" 2>/dev/null | head -n1 || true)
  [ -n "$art" ] || continue
  dir=$(mktemp -d)
  if gh run download "$run_id" --repo "$REPO" -n "$art" -D "$dir" >/dev/null 2>&1; then
    f=$(find "$dir" -name '*release-metadata.json' | head -n1)
    if [ -n "$f" ]; then
      base_sha="$run_sha"
      base_engine=$(jq -r '.release_engine // ""' "$f")
      base_release_version=$(jq -r '.shorebird_release_version // ""' "$f")
      # Staging flavors carry versionNameSuffix "-staging" (android/app/build.gradle.kts), so
      # Shorebird names the release 1.0.0-staging+N while the metadata records 1.0.0+N.
      if [ "$TARGET_ENV" = staging ] && [ -n "$base_release_version" ] && [[ "$base_release_version" != *-staging+* ]]; then
        base_release_version="${base_release_version/+/-staging+}"
      fi
      note "Last released full APK for $TARGET_ENV: run $run_id at ${run_sha:0:8} (engine: ${base_engine:-unknown})."
      break
    fi
  fi
done <<< "$run_rows"

# 3. What changed since that release.
affecting=""; needs_full=""
base_usable=false
if [ -n "$base_sha" ] && git cat-file -e "${base_sha}^{commit}" 2>/dev/null; then
  base_usable=true
  changed=$(git diff --name-only "$base_sha" "$HEAD_SHA" | drop_lib_docs)
  affecting=$(grep -E "$(affecting_re)" <<<"$changed" || true)
  needs_full=$( { grep -E "$(needs_full_re)" <<<"$changed" || true; non_dart_lib <<<"$changed"; } | sed '/^$/d' | sort -u)
fi

patch_ok=false
if $shorebird_ready && $base_usable && [ "$base_engine" = "shorebird" ] && [ -n "$base_release_version" ]; then patch_ok=true; fi

release_type=""; reason=""
case "$REQUESTED_TYPE" in
  full_apk)
    release_type=full_apk; reason="full_apk requested." ;;
  shorebird_patch)
    $shorebird_ready || die "shorebird_patch requested but Shorebird is not usable (an app id for $FLAVOR in shorebird.yaml and SHOREBIRD_TOKEN are both required)."
    $patch_ok || die "shorebird_patch requested but there is no Shorebird release to patch: the last released full APK for $TARGET_ENV is missing, expired, or was not a Shorebird release. Dispatch release_type=full_apk first."
    [ -z "$needs_full" ] || die "shorebird_patch requested, but these changes since the release cannot travel in a patch: $(csv <<<"$needs_full"). Dispatch release_type=full_apk."
    release_type=shorebird_patch; reason="shorebird_patch requested." ;;
  auto)
    if $base_usable && [ -z "$affecting" ]; then
      release_type=none; reason="No app-affecting change since the last released build (${base_sha:0:8})."
    elif ! $shorebird_ready; then
      release_type=full_apk; reason="Shorebird not usable for $FLAVOR (no app id or no token): full APK."
    elif ! $base_usable; then
      release_type=full_apk; reason="No previous released full APK found for $TARGET_ENV (or its commit is not in the checkout): full APK."
    elif [ "$base_engine" != "shorebird" ] || [ -z "$base_release_version" ]; then
      release_type=full_apk; reason="The last released APK was not built by Shorebird, so there is no Shorebird release to patch: full APK."
    elif [ -n "$needs_full" ]; then
      release_type=full_apk; reason="Changes a patch cannot carry: $(csv <<<"$needs_full")."
    else
      release_type=shorebird_patch; reason="Dart-only changes since ${base_sha:0:8}: $(csv <<<"$affecting")."
    fi ;;
  *) die "Unknown release_type '$REQUESTED_TYPE'." ;;
esac

engine=none
case "$release_type" in
  shorebird_patch) engine=shorebird ;;
  full_apk) if $shorebird_ready; then engine=shorebird; else engine=flutter; fi ;;
esac

note "$release_type via $engine. $reason"
emit release_type "$release_type"
emit release_engine "$engine"
emit shorebird_ready "$shorebird_ready"
emit base_sha "$base_sha"
emit patch_release_version "$base_release_version"
emit reason "$reason"
