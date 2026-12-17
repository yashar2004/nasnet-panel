#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION_FILE="${SCRIPT_DIR}/.last-release-version"
SEMVER_RE='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'

REMOTE="origin"
ASSUME_YES=0
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage: release-tag.sh [options] [<commit-hash> [<version>]]

Creates an annotated tag "v<version>" on <commit-hash>, pushes it to the remote, and
records the version in .last-release-version next to this script.

  <commit-hash>   full or abbreviated hash of the commit to release
  <version>       semantic version such as 0.1.6 (a leading "v" is accepted).
                  When omitted, the next version is derived from the last one used:
                  the patch number goes up by one, and after patch 9 the minor goes up
                  and the patch restarts at 0 (0.1.8 -> 0.1.9 -> 0.2.0).

The last version is read from .last-release-version, or from the newest vX.Y.Z tag when
that file does not exist yet. Missing values are asked for interactively.

Options:
  -r, --remote <name>   remote to push the tag to (default: origin)
  -y, --yes             do not ask for confirmation
  -n, --dry-run         validate and show the commands without running them
  -h, --help            show this help

Examples:
  release-tag.sh f256e4c6a7313d8fe1851967e64bc0e6552e256d
  release-tag.sh f256e4c6a7313d8fe1851967e64bc0e6552e256d 0.1.6
USAGE
}

fail() {
  printf 'error: %s\n' "$1" >&2
  exit 1
}

last_version() {
  local value=""
  if [[ -f "$VERSION_FILE" ]]; then
    value="$(tr -d '[:space:]' < "$VERSION_FILE")"
    value="${value#v}"
    [[ "$value" =~ $SEMVER_RE ]] || fail "$VERSION_FILE does not hold a valid version: \"$value\""
  else
    value="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n 1)"
    value="${value#v}"
  fi
  printf '%s' "${value:-0.0.0}"
}

next_version() {
  [[ "$1" =~ $SEMVER_RE ]]
  local major="${BASH_REMATCH[1]}" minor="${BASH_REMATCH[2]}" patch="${BASH_REMATCH[3]}"
  if (( patch >= 9 )); then
    minor=$(( minor + 1 )); patch=0
  else
    patch=$(( patch + 1 ))
  fi
  printf '%s.%s.%s' "$major" "$minor" "$patch"
}

positional=()
while (( $# )); do
  case "$1" in
    -r|--remote) REMOTE="${2:?--remote requires a name}"; shift 2 ;;
    -y|--yes) ASSUME_YES=1; shift ;;
    -n|--dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) usage >&2; fail "unknown option: $1" ;;
    *) positional+=("$1"); shift ;;
  esac
done

(( ${#positional[@]} <= 2 )) || { usage >&2; fail "too many arguments"; }
COMMIT="${positional[0]:-}"
VERSION="${positional[1]:-}"

command -v git >/dev/null 2>&1 || fail "git is not installed"
cd "$SCRIPT_DIR"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "not inside a git repository"

if [[ -z "$COMMIT" ]]; then
  read -r -p "Commit hash: " COMMIT
fi

LAST_VERSION="$(last_version)"
if [[ -z "$VERSION" ]]; then
  VERSION="$(next_version "$LAST_VERSION")"
  printf 'last version: %s, next version: %s\n' "$LAST_VERSION" "$VERSION"
fi

VERSION="${VERSION#v}"
[[ "$VERSION" =~ $SEMVER_RE ]] || fail "invalid version \"$VERSION\": expected MAJOR.MINOR.PATCH such as 0.1.6"
TAG="v${VERSION}"

[[ "$COMMIT" =~ ^[0-9a-fA-F]{7,40}$ ]] || fail "invalid commit hash \"$COMMIT\": expected 7 to 40 hexadecimal characters"
FULL_HASH="$(git rev-parse --verify --quiet "${COMMIT}^{commit}")" || fail "commit $COMMIT does not exist in this repository"

git remote get-url "$REMOTE" >/dev/null 2>&1 || fail "remote \"$REMOTE\" does not exist"
git config user.name >/dev/null 2>&1 && git config user.email >/dev/null 2>&1 \
  || fail "git user.name and user.email must be set to create an annotated tag"

git check-ref-format "refs/tags/${TAG}" || fail "\"$TAG\" is not a valid tag name"
if git rev-parse --verify --quiet "refs/tags/${TAG}" >/dev/null; then
  fail "tag $TAG already exists locally ($(git rev-parse --short "refs/tags/${TAG}^{commit}")); pass a different version"
fi
if ! REMOTE_TAGS="$(git ls-remote --tags "$REMOTE" "refs/tags/${TAG}" 2>&1)"; then
  fail "could not reach remote \"$REMOTE\": ${REMOTE_TAGS}"
fi
[[ -z "$REMOTE_TAGS" ]] || fail "tag $TAG already exists on $REMOTE; pass a different version"

if [[ -z "$(git branch -r --contains "$FULL_HASH" --list "${REMOTE}/*" 2>/dev/null)" ]]; then
  printf 'warning: commit %s is not on any %s branch you have fetched; run "git fetch %s" if it was pushed recently\n' \
    "${FULL_HASH:0:12}" "$REMOTE" "$REMOTE" >&2
  UNPUSHED=1
else
  UNPUSHED=0
fi

SUBJECT="$(git log -1 --format='%s' "$FULL_HASH")"
printf '\n'
printf '  tag:      %s\n' "$TAG"
printf '  commit:   %s\n' "$FULL_HASH"
printf '  subject:  %s\n' "$SUBJECT"
printf '  remote:   %s (%s)\n' "$REMOTE" "$(git remote get-url "$REMOTE")"
printf '\n  git tag -a %s %s -m "Release %s"\n' "$TAG" "$FULL_HASH" "$TAG"
printf '  git push %s %s\n\n' "$REMOTE" "$TAG"

if (( DRY_RUN )); then
  echo "dry run: nothing was created or pushed, ${VERSION_FILE##*/} was not updated"
  exit 0
fi

if (( ! ASSUME_YES )); then
  prompt="Create and push $TAG?"
  (( UNPUSHED )) && prompt="Create and push $TAG even though the commit is not on $REMOTE?"
  read -r -p "$prompt [y/N] " answer
  [[ "$answer" =~ ^[Yy]$ ]] || { echo "aborted"; exit 1; }
fi

git tag -a "$TAG" "$FULL_HASH" -m "Release $TAG"
if ! git push "$REMOTE" "$TAG"; then
  git tag -d "$TAG" >/dev/null
  fail "pushing $TAG to $REMOTE failed; the local tag was removed again"
fi

printf '%s\n' "$VERSION" > "$VERSION_FILE"
printf 'released %s at %s, recorded %s in %s\n' "$TAG" "${FULL_HASH:0:12}" "$VERSION" "${VERSION_FILE##*/}"
