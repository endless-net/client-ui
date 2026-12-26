#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C GOWORK=off
cd "$(git rev-parse --show-toplevel)"
sha=$(git rev-parse HEAD)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

archive() {
  git archive --format=tar "$sha:api" --mtime="$(git show -s --format=%cI "$sha")" | gzip -n > "$1"
}

check() (
  archive "$tmp/source.tar.gz"
  mkdir "$tmp/rebuild"
  cd "$tmp/rebuild"
  tar -xzf ../source.tar.gz
  files() {
    find . -type f \( -name '*.pb.go' -o -name '*.connect.go' -o -path './dart/lib/src/gen/*.dart' -o -name extension.binpb \) -printf '%P\n' | sort
  }
  files > ../paths
  test -s ../paths
  cut -c 67- generated.sha256 | sort > ../declared
  diff -u ../declared ../paths
  sha256sum --strict --quiet -c generated.sha256
  while IFS= read -r path; do rm -- "$path"; done < ../paths
  (cd tooling/dart && dart pub get --enforce-lockfile)
  buf format --diff --exit-code
  buf lint
  buf generate
  buf build --as-file-descriptor-set -o extension.binpb
  goimports -w .
  files > ../rebuilt
  diff -u ../paths ../rebuilt
  sha256sum --strict --quiet -c generated.sha256
  go build -mod=readonly ./...
  go vet -mod=readonly ./...
  go test -mod=readonly -short ./...
  (cd dart && dart pub get --enforce-lockfile && dart analyze --fatal-infos && dart test)
)

publish() {
  local tag=${GITHUB_REF_NAME:?} repo=endless-net/client-ui
  [[ $GITHUB_REPOSITORY == "$repo" && $GITHUB_REF == "refs/tags/$tag" && $GITHUB_SHA == "$sha" ]]
  [[ $tag =~ ^api/v0\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
  git fetch --no-tags origin +refs/heads/main:refs/remotes/origin/main
  git merge-base --is-ancestor "$sha" origin/main
  git fetch --no-tags origin "refs/tags/$tag"
  test "$(git rev-parse 'FETCH_HEAD^{commit}')" = "$sha"
  test "$(gh run list -R "$repo" --workflow api-ci.yml --event push --branch main --commit "$sha" \
    --status success --limit 1 --json headSha --jq '.[0].headSha')" = "$sha"

  local name="client-ui-api-${tag//\//-}-source-any.tar.gz"
  archive "$tmp/$name"
  cd "$tmp"
  jq -n --arg tag "$tag" --arg commit "$sha" '{component:"client-ui",tag:$tag,commit:$commit}' > source.json
  sha256sum "$name" > checksums.txt
  local info draft file
  view() {
    gh release view "$tag" -R "$repo" --json tagName,targetCommitish,isDraft,isPrerelease,assets
  }
  if ! info=$(view); then
    gh release create "$tag" -R "$repo" --verify-tag --draft --target "$sha" --title "$tag" --generate-notes
    info=$(view)
  fi
  jq -e --arg tag "$tag" --arg sha "$sha" \
    '.tagName==$tag and .targetCommitish==$sha and (.isPrerelease==false)' <<< "$info" >/dev/null
  draft=$(jq -r '.isDraft' <<< "$info")
  for file in "$name" source.json checksums.txt; do
    if ! jq -e --arg file "$file" 'any(.assets[]; .name==$file)' <<< "$info" >/dev/null; then
      test "$draft" = true
      gh release upload "$tag" "$file" -R "$repo"
    fi
  done
  info=$(view)
  test "$(jq '.assets|length' <<< "$info")" = 3
  for file in "$name" source.json checksums.txt; do
    jq -e --arg file "$file" --arg digest "sha256:$(sha256sum "$file" | cut -d' ' -f1)" \
      'any(.assets[]; .name==$file and .digest==$digest)' <<< "$info" >/dev/null
  done
  if [[ $draft == true ]]; then
    gh release edit "$tag" -R "$repo" --draft=false --latest=false
  fi
  view | jq -e '.isDraft==false and .isPrerelease==false' >/dev/null
}

case ${1:-} in
  check) check ;;
  publish) publish ;;
  *) exit 2 ;;
esac
