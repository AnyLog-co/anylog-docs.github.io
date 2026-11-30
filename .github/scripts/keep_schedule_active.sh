#!/usr/bin/env bash
# GitHub disables scheduled workflows after 60 days without a push to the repository.
# Documentation edits land in AnyLog-co/documentation, so this repo can sit idle while
# the site content changes. A push to any branch refreshes that activity timer.
set -euo pipefail

branch="workflow-keepalive"
max_age_days=14

if [[ -z "${GITHUB_REPOSITORY:-}" || -z "${GH_TOKEN:-}" ]]; then
  echo "Keepalive runs in GitHub Actions, where GITHUB_REPOSITORY and GH_TOKEN are set."
  exit 0
fi

last="$(gh api "repos/${GITHUB_REPOSITORY}/commits?sha=${branch}&per_page=1" --jq '.[0].commit.committer.date' 2>/dev/null || true)"
if [[ -n "${last}" ]]; then
  last_epoch="$(date -u -d "${last}" +%s)"
  now_epoch="$(date -u +%s)"
  age_days="$(( (now_epoch - last_epoch) / 86400 ))"
  if (( age_days < max_age_days )); then
    echo "Scheduled publishing keepalive is ${age_days} days old (${last})."
    exit 0
  fi
  echo "Scheduled publishing keepalive is stale (${last}). Refreshing ${branch}."
else
  echo "Creating ${branch} so scheduled publishing stays enabled."
fi

workdir="$(mktemp -d)"
trap 'rm -rf "${workdir}"' EXIT

if [[ -n "${last}" ]]; then
  gh repo clone "${GITHUB_REPOSITORY}" "${workdir}" -- --depth 1 --branch "${branch}"
else
  git init -b "${branch}" "${workdir}"
fi

export GIT_AUTHOR_NAME="github-actions[bot]"
export GIT_AUTHOR_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
export GIT_COMMITTER_NAME="${GIT_AUTHOR_NAME}"
export GIT_COMMITTER_EMAIL="${GIT_AUTHOR_EMAIL}"

cd "${workdir}"
mkdir -p .github
date -u +%Y-%m-%dT%H:%M:%SZ > .github/workflow-keepalive
git add .github/workflow-keepalive
git commit -m "Keep scheduled documentation publishing active."

gh auth setup-git
if ! git remote get-url origin >/dev/null 2>&1; then
  git remote add origin "https://github.com/${GITHUB_REPOSITORY}.git"
fi
git push origin "HEAD:${branch}"
echo "Pushed ${branch}."
