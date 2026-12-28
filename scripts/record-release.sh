#!/usr/bin/env bash
# Record this project's releases in Mori, each with its notes and source.
#
#   scripts/record-release.sh TAG          record one release; safe to repeat
#   scripts/record-release.sh --plan       show every release tag and what a backfill would do
#   scripts/record-release.sh --show TAG   print the notes and metadata one release would get
#   scripts/record-release.sh --backfill   record every release the plan lists, oldest first
#
# Mori keeps every recorded release, note and metadata revision permanently. Only TAG and --backfill
# write. --backfill never replaces notes or metadata claims a release already has, and a rerun
# continues where an earlier one stopped. It also adds a breaking claim or migration link that a
# recorded release lacks, such as an upgrade guide published after the tag.
# Installed by the adopt-releases blueprint (mori://shinzui/mori).
set -euo pipefail

# --- This project's settings -------------------------------------------------------------------
project='shinzui/keiro' # Registered Mori reference, such as shinzui/example
# Only the umbrella keiro-<version> tag is the project's release; keiro-core-<version> and the
# other sibling package tags do not match. The version is recorded without the keiro- prefix.
tag_regex='^keiro-([0-9]+([.][0-9]+)*)$' # Matches release tags only; group 1 is the recorded version
repo_url='https://github.com/shinzui/keiro' # https://github.com/OWNER/REPO for comparison links, or empty
title='keiro'        # Prefix of the note title: Example gives "Example 1.2.3"; empty for no title
# Where the notes come from. The first source that has them wins; leave the others empty.
notes_file=''        # File in the tagged commit: docs/releases/{tag}.md or notes/{version}.md
changelog='CHANGELOG.md' # Changelog with one section per version: CHANGELOG.md
changelog_package='' # Word a section heading must also contain, when packages share a changelog
github_notes=''      # yes to use the GitHub release body (needs gh and repo_url)
channel='stable'     # Channel of an ordinary release
prerelease_regex=''  # Versions matching this are prereleases on the preview channel: -(alpha|beta|rc)
mark_breaking='yes'  # yes to mark a release breaking when its notes do; empty to leave it unknown
# Where a release's upgrade guide is, for its migration link (needs repo_url). The first one wins.
# In migration_file, {version-dashed} is the version with dashes: 1-2-3.
migration_file='blueprints/keiro-upgrade/migrations/*-to-{version}.md' # File per release, * allowed: blueprints/example-upgrade/migrations/*-to-{version}.md
migration_section='yes' # yes to link a Migration or Upgrade notes section in the release's notes
# -----------------------------------------------------------------------------------------------

note_limit=65536 # Mori's limit, in bytes
mori=${MORI_BIN:-mori}

die() { printf 'record-release: %s\n' "$*" >&2; exit 1; }

version_of() { [[ $1 =~ $tag_regex ]] && printf '%s' "${BASH_REMATCH[1]}"; }

# Release tags, oldest first; tags made at the same moment are in version order.
release_tags() {
  local ref
  while read -r ref; do
    ref=${ref#refs/tags/}
    if [[ $ref =~ $tag_regex ]]; then printf '%s\n' "$ref"; fi
  done < <(git for-each-ref --sort=version:refname --sort=creatordate --format='%(refname)' refs/tags)
}

# The next lower release this one descends from, so a backport compares with its own line.
previous_tag() {
  local tag=$1 candidate seen=''
  while read -r candidate; do
    [[ $candidate =~ $tag_regex ]] || continue
    if [ -n "$seen" ]; then printf '%s' "$candidate"; return; fi
    if [ "$candidate" = "$tag" ]; then seen=yes; fi
  done < <(git tag --merged "refs/tags/$tag^{commit}" --sort=-version:refname)
}

# A version's changelog section without its heading, or with "line" the line number of that heading.
# Headings inside code fences do not count, and a version recorded with its tag prefix still matches a
# heading that has only the number.
changelog_section() {
  awk -v version="$1" -v want="${2:-}" -v package="$changelog_package" '
    BEGIN { sub(/^[^0-9]*/, "", version) }
    /^[ ]*(```|~~~)/ { fence = !fence }
    !fence && /^#+[ \t]/ {
      level = index($0, " ") - 1
      if (inside && level <= start) exit
      if (!inside) {
        heading = $0
        gsub(/[][(),:#*`]/, " ", heading)
        found = 0; named = (package == "")
        count = split(heading, words, /[ \t]+/)
        for (i = 1; i <= count; i++) {
          if (words[i] == version || words[i] == "v" version) found = 1
          if (words[i] == package) named = 1
        }
        if (found && named) {
          if (want == "line") { print NR; exit }
          inside = 1; start = level; next
        }
      }
    }
    inside && !NF { blank++; next }
    inside { while (printed && blank > 0) { print ""; blank-- }; blank = 0; print; printed = 1 }
  '
}

has_text() { grep -q '[^[:space:]]' "$1"; }

# Write a release's notes to FILE and name their source in notes_source, empty when there are none.
# When they come from the tagged commit, notes_path is their file there and FILE.whole its content.
write_notes() {
  local tag=$1 version=$2 file=$3 path ref problem
  notes_source=''
  notes_path=''
  : > "$file"
  if [ -n "$notes_file" ]; then
    path=${notes_file//'{tag}'/$tag}
    path=${path//'{version}'/$version}
    if git cat-file -e "refs/tags/$tag:$path" 2>/dev/null; then
      git show "refs/tags/$tag:$path" > "$file"
      if has_text "$file"; then
        notes_source=$path
        notes_path=$path
        cp "$file" "$file.whole"
        return
      fi
    fi
  fi
  if [ -n "$changelog" ]; then
    # The section as released, or one written into the changelog later.
    for ref in "refs/tags/$tag" HEAD; do
      git cat-file -e "$ref:$changelog" 2>/dev/null || continue
      git show "$ref:$changelog" > "$file.whole"
      changelog_section "$version" < "$file.whole" > "$file"
      if has_text "$file"; then
        notes_source=$changelog
        if [ "$ref" = HEAD ]; then notes_source="$changelog (HEAD)"; else notes_path=$changelog; fi
        return
      fi
    done
  fi
  if [ "$github_notes" = yes ]; then
    if gh release view "$tag" --repo "${repo_url#https://github.com/}" --json body --jq .body > "$file" 2> "$file.error" < /dev/null; then
      if has_text "$file"; then notes_source='GitHub release'; return; fi
    else
      problem=$(cat "$file.error")
      case $problem in *'release not found'*) ;; *) die "cannot read the GitHub release of $tag: $problem" ;; esac
    fi
  fi
  : > "$file"
}

# Whether lower-case text says that there is nothing to report.
awk_none='function none(text) { return text ~ /^[^a-z0-9]*((none|n\/a)[ \t]*([.,;:*_]|$)|no (breaking|migration))/ }'

# Whether notes mark a breaking change: a heading with the word, such as "Breaking Changes" or
# "Changed (breaking)", or a label, such as "**Breaking:**", "__Breaking__", "(breaking):" or
# "BREAKING CHANGE:". Other prose does not count, nor does a mark followed by "None." Notes without a
# mark prove nothing, so the script never claims that a release is not breaking.
marks_breaking() {
  [ "$mark_breaking" = yes ] || return 1
  awk "$awk_none"'
    /^[ ]*(```|~~~)/ { fence = !fence; next }
    fence || !NF { next }
    { line = tolower($0) }
    /^#+[ \t]/ {
      level = index($0, " ") - 1
      if (pending && level > start) next
      pending = (line ~ /[^a-z-]breaking([^a-z]|$)/ && line !~ /(no|not) breaking/)
      start = level
      next
    }
    pending { pending = 0; if (!none(line)) { found = 1; exit } }
    match(line, /(\*\*|__)breaking([^a-z]|$)|\(breaking\)[*_]*:|^[-* \t]*breaking( [a-z]+)? changes?:/) {
      rest = substr(line, RSTART + RLENGTH)
      sub(/^[^a-z]*changes?/, "", rest)
      if (!none(rest)) { found = 1; exit }
    }
    END { exit !found }
  ' "$1"
}

# GitHub's anchor for the Migration or Upgrade notes section below line START of FILE, up to the next
# heading as high as the one on that line. Repeated headings get -1, -2 and so on. START 0 is the
# whole file.
migration_anchor() {
  awk -v start="$2" "$awk_none"'
    /^[ ]*(```|~~~)/ { fence = !fence }
    !fence && /^#+[ \t]/ {
      level = index($0, " ") - 1
      if (start && NR > start && level <= top) exit
      if (NR == start) top = level
      slug = tolower($0)
      gsub(/^#+[ \t]+|[ \t#:]+$/, "", slug)
      gsub(/[^a-z0-9 _-]/, "", slug)
      gsub(/ /, "-", slug)
      count = seen[slug]++
      if (anchor != "" && level > under) next
      anchor = ""
      if (NR > start && slug ~ /^(migration|migrating|upgrade|upgrading)(-notes?|-guide|-steps)?$/) {
        anchor = slug (count ? "-" count : "")
        under = level
      }
      next
    }
    anchor != "" && NF { if (!none(tolower($0))) { print anchor; exit }; anchor = "" }
  ' "$1"
}

# Put the link to a release's upgrade guide in migration_url, empty when there is none. Call it after
# write_notes with the same FILE. A guide published after the tag is linked on the default branch.
find_migration() {
  local tag=$1 version=$2 file=$3 pattern folder ref path match='' start=0 anchor published=HEAD
  migration_url=''
  [ -n "$repo_url" ] || return 0
  if [ -n "$migration_file" ]; then
    pattern=${migration_file//'{tag}'/$tag}
    pattern=${pattern//'{version}'/$version}
    pattern=${pattern//'{version-dashed}'/${version//./-}}
    folder=${pattern%%'*'*}
    case $folder in */*) folder=${folder%/*}/ ;; *) folder=. ;; esac
    if git rev-parse -q --verify refs/remotes/origin/HEAD > /dev/null; then published=refs/remotes/origin/HEAD; fi
    for ref in "refs/tags/$tag" "$published"; do
      # With several, the guide from the nearest earlier version.
      match=$(git ls-tree -r --name-only "$ref" -- "$folder" | sort -V |
        while read -r path; do
          # shellcheck disable=SC2053 # The pattern is a glob.
          if [[ $path == $pattern ]]; then printf '%s\n' "$path"; fi
        done | tail -n 1)
      if [ -n "$match" ]; then
        if [ "$ref" = "$published" ]; then migration_url="$repo_url/blob/HEAD/$match"; else migration_url="$repo_url/blob/$tag/$match"; fi
        break
      fi
    done
  fi
  if [ -z "$migration_url" ] && [ "$migration_section" = yes ] && [ -n "$notes_path" ]; then
    if [ "$notes_path" = "$changelog" ]; then start=$(changelog_section "$version" line < "$file.whole"); fi
    anchor=$(migration_anchor "$file.whole" "$start")
    if [ -n "$anchor" ]; then migration_url="$repo_url/blob/$tag/$notes_path#$anchor"; fi
  fi
  case $migration_url in *[\"\ \|]*) die "the upgrade guide of $tag has a name that cannot be linked: $migration_url" ;; esac
}

# BREAKING is yes to claim a breaking release; anything else makes no claim. Call it after
# find_migration.
write_metadata() {
  local tag=$1 version=$2 breaking=$3 file=$4 previous compare='' prerelease=false channel_name=$channel claim=''
  case $tag in *'"'*) die "tag $tag contains a quote" ;; esac
  if [ -n "$repo_url" ]; then
    previous=$(previous_tag "$tag")
    if [ -n "$previous" ]; then compare=",\"compare_url\":\"$repo_url/compare/$previous...$tag\""; fi
  fi
  if [ -n "$prerelease_regex" ] && [[ $version =~ $prerelease_regex ]]; then
    prerelease=true
    channel_name=preview
  fi
  if [ "$breaking" = yes ]; then claim=',"breaking":true'; fi
  if [ -n "$migration_url" ]; then claim="$claim,\"migration_url\":\"$migration_url\""; fi
  printf '{"channel":"%s","prerelease":%s%s,"source_control":{"commit":"%s","tag":"%s"%s}}\n' \
    "$channel_name" "$prerelease" "$claim" "$(git rev-parse "refs/tags/$tag^{commit}")" "$tag" "$compare" > "$file"
}

# The tag's own time, because the first recorded time is permanent.
tag_time() { TZ=UTC git for-each-ref --format='%(creatordate:format-local:%Y-%m-%dT%H:%M:%SZ)' "refs/tags/$1"; }

require_tag() {
  version_of "$1" > /dev/null || die "$1 is not a release tag (tag_regex is $tag_regex)"
  git rev-parse -q --verify "refs/tags/$1^{commit}" > /dev/null || die "no tag $1 in this checkout; fetch tags first"
}

check_note_size() {
  local size
  size=$(($(wc -c < "$1")))
  [ "$size" -le "$note_limit" ] || die "the notes of $2 are $size bytes; Mori accepts $note_limit"
}

# record TAG WHAT BREAKING [RELEASE_ID]: WHAT names the attachments to send, from "notes metadata".
# BREAKING is yes, no, or "notes" to decide from the notes.
record() {
  local tag=$1 what=$2 breaking=$3 release_id=${4:-} version args
  version=$(version_of "$tag")
  write_notes "$tag" "$version" "$work/notes"
  check_note_size "$work/notes" "$tag"
  if [ "$breaking" = notes ] && marks_breaking "$work/notes"; then breaking=yes; fi
  find_migration "$tag" "$version" "$work/notes"
  write_metadata "$tag" "$version" "$breaking" "$work/metadata"
  args=("$project" "$version" --released-at "$(tag_time "$tag")" --source "git-tag:$tag")
  if [ -n "$release_id" ]; then args+=(--expect-release-event-id "$release_id"); fi
  case $what in *notes*)
    if [ -n "$notes_source" ]; then
      args+=(--notes-file "$work/notes")
      if [ -n "$title" ]; then args+=(--title "$title $version"); fi
    else
      printf 'record-release: no notes found for %s; recording it without them\n' "$tag" >&2
    fi ;;
  esac
  case $what in *metadata*) args+=(--metadata-file "$work/metadata") ;; esac
  "$mori" registry release record "${args[@]}" < /dev/null
}

# Add the breaking claim and migration link that Mori's metadata lacks. A replacement is a complete
# snapshot, so send every current claim back; --replace refuses if someone changed them since the plan.
add_claims() {
  local tag=$1 breaking=$2 release_id=$3 version detail
  version=$(version_of "$tag")
  detail="$work/details/$version"
  write_notes "$tag" "$version" "$work/notes"
  find_migration "$tag" "$version" "$work/notes"
  write_metadata "$tag" "$version" "$breaking" "$work/claims"
  jq --slurpfile new "$work/claims" '.metadata.data as $now
    | $now + ($new[0] | {breaking, migration_url} | with_entries(select(.value != null and $now[.key] == null)))' \
    "$detail" > "$work/metadata"
  "$mori" registry release metadata "$project" "$version" --expect-release-event-id "$release_id" \
    --replace "$(jq -er '.metadata.metadata_event_id' "$detail")" --file "$work/metadata" < /dev/null
}

# Write "TAG|RELEASE_ID|WHAT|STATUS|SOURCE|BREAKING|MIGRATION" to $work/plan for every release tag,
# reading Mori only.
make_plan() {
  local tag version release_id what status detail duplicate breaking
  command -v jq > /dev/null || die 'jq is needed for --plan and --backfill'
  release_tags > "$work/tags"
  [ -s "$work/tags" ] || die "no tag matches $tag_regex; fetch tags or correct tag_regex"
  : > "$work/versions"
  while read -r tag; do printf '%s\n' "$(version_of "$tag")" >> "$work/versions"; done < "$work/tags"
  duplicate=$(sort "$work/versions" | uniq -d | tr '\n' ' ')
  [ -z "$duplicate" ] || die "several tags give the same version: $duplicate; narrow tag_regex"

  "$mori" registry releases "$project" --limit 1000000 --json < /dev/null > "$work/releases" ||
    die "cannot read the releases of $project; is it registered?"
  jq -r '.releases[].version' "$work/releases" | sort > "$work/recorded"
  mkdir -p "$work/details"
  # Each read opens its own database connection, so do a few at once.
  sort "$work/versions" | comm -12 - "$work/recorded" |
    xargs -P 8 -I '{}' sh -c '"$1" registry release show "$2" "$3" --json < /dev/null > "$4/details/$3"' _ "$mori" "$project" '{}' "$work"

  : > "$work/plan"
  while read -r tag; do
    version=$(version_of "$tag")
    detail="$work/details/$version"
    write_notes "$tag" "$version" "$work/notes"
    check_note_size "$work/notes" "$tag"
    # Notes corrected in Mori decide the claim, so that the two agree.
    cp "$work/notes" "$work/current"
    if [ -e "$detail" ] && jq -e '.note != null' "$detail" > /dev/null; then
      jq -r '.note.body' "$detail" > "$work/current"
    fi
    breaking=no
    if marks_breaking "$work/current"; then breaking=yes; fi
    find_migration "$tag" "$version" "$work/notes"
    if [ ! -e "$detail" ]; then
      release_id=''
      what='notes metadata'
      status=record
    else
      release_id=$(jq -er '.release.source_event_id' "$detail")
      what=''
      status=recorded
      if jq -e '.note == null' "$detail" > /dev/null; then
        if [ -n "$notes_source" ]; then what=notes; fi
      elif [ -n "$notes_source" ] && ! jq -e --rawfile body "$work/notes" '.note.body == $body' "$detail" > /dev/null; then
        status='recorded; Mori keeps its different notes'
      fi
      if jq -e '.metadata == null' "$detail" > /dev/null; then
        what="$what metadata"
      else
        if [ "$breaking" = yes ] && jq -e '.metadata.data.breaking == null' "$detail" > /dev/null; then what="$what breaking"; fi
        if [ -n "$migration_url" ] && jq -e '.metadata.data.migration_url == null' "$detail" > /dev/null; then what="$what migration"; fi
      fi
      what=${what# }
      if [ -n "$what" ]; then status="add $what"; fi
    fi
    printf '%s|%s|%s|%s|%s|%s|%s\n' "$tag" "$release_id" "$what" "$status" "${notes_source:-NO NOTES}" "$breaking" "$migration_url" >> "$work/plan"
  done < "$work/tags"
}

print_plan() {
  local tag release_id what status source breaking migration pending=0 total=0
  while IFS='|' read -r tag release_id what status source breaking migration; do
    if [ "$breaking" = yes ]; then breaking=breaking; else breaking=-; fi
    printf '%-24s %-20s %-12s %-28s %-9s %s\n' "$tag" "$(tag_time "$tag")" "$(version_of "$tag")" "$source" "$breaking" "$status"
    if [ -n "$migration" ]; then printf '%-24s migration: %s\n' '' "$migration"; fi
    total=$((total + 1))
    if [ -n "$what" ]; then pending=$((pending + 1)); fi
  done < "$work/plan"
  printf '%s release tags; %s to write to %s\n' "$total" "$pending" "$project"
}

backfill() {
  local tag release_id what status source breaking migration
  while IFS='|' read -r tag release_id what status source breaking migration <&3; do
    [ -n "$what" ] || continue
    printf '%s: %s\n' "$tag" "$status"
    case $what in *notes* | *metadata*) record "$tag" "$what" "$breaking" "$release_id" ;; esac
    case $what in *breaking* | *migration*) add_claims "$tag" "$breaking" "$release_id" ;; esac
  done 3< "$work/plan"
}

# A Nix shell without git points Apple's /usr/bin/git at an SDK that has none.
git --version > /dev/null 2>&1 || unset DEVELOPER_DIR
cd "$(git rev-parse --show-toplevel)"
[ -n "$project" ] || die 'set project at the top of this script'
"$mori" registry release note --help > /dev/null 2>&1 || die 'this mori cannot attach release notes; upgrade it'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

case "$#:${1:-}" in
  1:--plan) make_plan; print_plan ;;
  1:--backfill) make_plan; backfill ;;
  2:--show)
    require_tag "$2"
    write_notes "$2" "$(version_of "$2")" "$work/notes"
    breaking=no
    if marks_breaking "$work/notes"; then breaking=yes; fi
    find_migration "$2" "$(version_of "$2")" "$work/notes"
    write_metadata "$2" "$(version_of "$2")" "$breaking" "$work/metadata"
    printf 'notes from: %s\n\n' "${notes_source:-nowhere}"
    cat "$work/notes"
    printf '\n'
    cat "$work/metadata" ;;
  1:-* | 0:* | 2:*) die 'usage: record-release.sh TAG | --plan | --show TAG | --backfill' ;;
  1:*) require_tag "$1"; record "$1" 'notes metadata' notes ;;
  *) die 'usage: record-release.sh TAG | --plan | --show TAG | --backfill' ;;
esac
