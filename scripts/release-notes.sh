#!/usr/bin/env bash
# The body of a GitHub release: the commits since the previous v* tag, grouped by commitizen type.
#
#   scripts/release-notes.sh v0.2.0
#   scripts/release-notes.sh v0.2.0 --since v0.1.0 --out notes.md
#
# Adapted from the Keber repository's script of the same name. Fermata ships one thing, so there
# are no tag prefixes or path filters, and the list stands alone, without a written summary.
# Features, fixes and breaking changes get sections; plans, docs, tests and the rest fold away.
# A line above them says which of the release's files to download.
#
# Needs git and awk. Run from anywhere in the repository.
set -euo pipefail

TAG=""
SINCE=""
OUT=""
REPO="${GITHUB_REPOSITORY:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --since) SINCE="${2:?--since needs a ref}"; shift 2 ;;
    --out) OUT="${2:?--out needs a path}"; shift 2 ;;
    --repo) REPO="${2:?--repo needs owner/name}"; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "release-notes: unknown option $1" >&2; exit 2 ;;
    *) TAG="$1"; shift ;;
  esac
done

[ -n "$TAG" ] || { echo "release-notes: which tag? e.g. v0.2.0" >&2; exit 2; }
cd "$(git rev-parse --show-toplevel)"
git rev-parse --verify --quiet "$TAG^{commit}" >/dev/null || { echo "release-notes: no such ref '$TAG'" >&2; exit 2; }

# The release before this one is the nearest v* tag behind it, so a fix released from an older
# line compares against that line, not against whatever was tagged last.
if [ -z "$SINCE" ]; then
  SINCE="$(git describe --tags --abbrev=0 --match 'v[0-9]*' "$TAG^" 2>/dev/null || true)"
fi
if [ -n "$SINCE" ]; then
  RANGE="$SINCE..$TAG"
  HEADER=""
  LINK="https://github.com/$REPO/compare/$SINCE...$TAG"
else
  RANGE="$TAG"
  HEADER="The first release."
  LINK="https://github.com/$REPO/commits/$TAG"
fi

# A commit is a record; \x1f separates its fields and \x1e its neighbours, because a body holds
# newlines and blank lines.
commits="$(git log --no-merges --reverse --pretty=format:'%h%x1f%s%x1f%b%x1e' "$RANGE")"

# Two of the release's files hold the app (release.yml). People want the disk image.
DOWNLOAD='Download `Fermata-macos-arm64.dmg`, open it and drag Fermata to Applications. `Fermata-macos-arm64.zip` is what Check for Updates installs.'

body() {
  printf '%s\n\n' "$DOWNLOAD"
  [ -z "$HEADER" ] || printf '%s\n\n' "$HEADER"
  if [ -z "${commits//[$'\n\x1e']/}" ]; then
    echo "No changes since $SINCE."
  else
    printf '%s' "$commits" | awk -v repo="$REPO" '
      BEGIN { RS = "\x1e"; FS = "\x1f" }
      {
        sha = $1
        sub(/^[\n\r]+/, "", sha)          # git puts a newline between records
        if (sha == "") next
        subject = $2; body = $3
        type = ""; scope = ""; text = subject; breaking = 0

        if (match(subject, /^[a-zA-Z]+(\([^)]*\))?!?: /)) {
          head = substr(subject, 1, RLENGTH - 2)
          text = substr(subject, RLENGTH + 1)
          if (head ~ /!$/) { breaking = 1; sub(/!$/, "", head) }
          if (match(head, /\(/)) {
            type = tolower(substr(head, 1, RSTART - 1))
            scope = substr(head, RSTART + 1, length(head) - RSTART - 1)
          } else {
            type = tolower(head)
          }
        }
        if (body ~ /BREAKING CHANGE/) breaking = 1

        if (breaking)              key = "breaking"
        else if (type == "feat")   key = "feat"
        else if (type == "fix")    key = "fix"
        else if (type == "perf")   key = "perf"
        else {
          key = "other"
          if (type == "") type = "other"
          if (!(type in seen)) { seen[type] = 1; kinds = kinds (kinds ? ", " : "") type }
        }

        entry = "- "
        if (scope != "") entry = entry "**" scope "**: "
        link = (repo == "") ? "`" sha "`" : "[`" sha "`](https://github.com/" repo "/commit/" sha ")"
        lines[key] = lines[key] entry text " (" link ")\n"
        count[key]++
      }
      function section(key, heading) {
        if (count[key] > 0) printf "## %s\n\n%s\n", heading, lines[key]
      }
      END {
        section("breaking", "Breaking changes")
        section("feat", "Features")
        section("fix", "Fixes")
        section("perf", "Performance")
        if (count["other"] > 0)
          printf "<details><summary>Also in this release: %d commit%s (%s)</summary>\n\n%s</details>\n\n",
            count["other"], (count["other"] == 1 ? "" : "s"), kinds, lines["other"]
      }
    '
  fi
  [ -z "$REPO" ] || echo "**Full changelog**: $LINK"
}

if [ -n "$OUT" ]; then
  body > "$OUT"
  echo "release-notes: ${SINCE:-the first commit}..$TAG -> $OUT" >&2
else
  body
fi
