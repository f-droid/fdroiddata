#! /usr/bin/env bash

set -e

cd "$(dirname "$(dirname "${BASH_SOURCE[0]}")")"

glab="glab --repo fdroid/fdroiddata"

function retry {
  while output="$("$@")"; [[ $? != 0 ]]; do
    continue
  done
  echo "$output"
}

function repo_time {
  if [[ $1 =~ https://github.com/.* ]]; then
    curl -s $(echo $1 | sed -e 's|github.com|api.github.com/repos|') \
    | jq -r '"\((now - (.created_at | sub("\\.[0-9]+"; "") | fromdateiso8601)) / 3600 / 24 | floor) \(.stargazers_count)"'
  elif [[ $1 =~ https://codeberg.org/.* ]]; then
    curl -s $(echo $1 | sed -e 's|codeberg.org|codeberg.org/api/v1/repos|') \
    | jq -r '"\((now - (.created_at | sub("\\.[0-9]+"; "") | fromdateiso8601)) / 3600 / 24 | floor) \(.stars_count)"'
  elif  [[ $1 =~ https://codeberg.org/.* ]]; then
    glab repo view $1 -F json \
    | jq -r '"\((now - (.created_at | sub("\\.[0-9]+"; "") | fromdateiso8601)) / 3600 / 24 | floor) \(.star_count)"'
  fi
}

echo "Fetching MR list..."
mr_list=$(retry $glab mr list --not-label "New App,review-requested,waiting-on-response,waiting-for-upstream,fdroid-bot,too-young" --per-page 100 -F json | jq -r 'map(select(.labels | map(. != "waiting-for-upstream") | all) | .iid)[]')
for mr in $mr_list; do
  echo "Checking $mr"
  mr_stat=$(retry $glab mr view $mr -F json)
  if [[ $(echo $mr_stat | jq -r '.first_contribution') == "false" ]]; then continue; fi
  diff="$(retry $glab mr diff $mr --raw)"
  for appid in $(echo "$diff"| git apply --whitespace=nowarn --summary | sed -n "s|^ create mode .* metadata/\(.*\).yml|\1|p"); do
    TMP_DIR=$(mktemp -d)
    (cd $TMP_DIR && echo "$diff" | git apply --whitespace=nowarn --include="metadata/$appid.yml")
    repo=$(sed -n -E 's#\s*Repo: (https://(github.com|gitlab.com|codeberg.org)/.*)#\1#p' "$TMP_DIR/metadata/$appid.yml" | sed 's/.git$//')
    echo Checking repo $repo
    if [[ "$repo" ]]; then
      if [[ $(curl -s -o /dev/null -w "%{http_code}" $repo) == "404" ]]; then echo "$repo 404"; continue; fi
      read -r created star <<< $(repo_time $repo)
      echo $repo is created at $created days ago with $star stars
      if [[ $created -lt 180 && $star -lt 10 ]]; then
        echo $repo is too young
        retry $glab mr update $mr --label "too-young"
      fi
    fi
  done
done
