#!/usr/bin/env bash
# GitHub disables scheduled workflows in a public repository after 60 days
# without a commit on the default branch. Documentation edits land in
# AnyLog-co/documentation, so this repository would otherwise go quiet and
# publishing would stop. Refresh a timestamp on the default branch before
# that window closes.
set -euo pipefail

max_age_days=14
keepalive_file=".github/workflow-keepalive"

if [[ -z "${GITHUB_REPOSITORY:-}" || -z "${GH_TOKEN:-}" ]]; then
  echo "Keepalive runs in GitHub Actions, where GITHUB_REPOSITORY and GH_TOKEN are set."
  exit 0
fi

default_branch="$(gh repo view "${GITHUB_REPOSITORY}" --json defaultBranchRef --jq .defaultBranchRef.name)"
last="$(gh api "repos/${GITHUB_REPOSITORY}/commits?sha=${default_branch}&per_page=1" --jq '.[0].commit.committer.date')"
last_epoch="$(date -u -d "${last}" +%s)"
now_epoch="$(date -u +%s)"
age_days="$(( (now_epoch - last_epoch) / 86400 ))"
if (( age_days < max_age_days )); then
  echo "Default branch ${default_branch} was updated ${age_days} days ago (${last})."
  exit 0
fi

if [[ -z "${KEEPALIVE_DEPLOY_KEY:-}" ]]; then
  echo "KEEPALIVE_DEPLOY_KEY is not set; cannot commit activity onto ${default_branch}."
  exit 1
fi

echo "Default branch ${default_branch} was updated ${age_days} days ago (${last}). Committing activity."

workdir="$(mktemp -d)"
key_file="$(mktemp)"
known_hosts="$(mktemp)"
trap 'rm -rf "${workdir}" "${key_file}" "${known_hosts}"' EXIT
printf '%s\n' "${KEEPALIVE_DEPLOY_KEY}" > "${key_file}"
chmod 600 "${key_file}"
gh repo clone "${GITHUB_REPOSITORY}" "${workdir}" -- --depth 1 --branch "${default_branch}" --single-branch

export GIT_AUTHOR_NAME="github-actions[bot]"
export GIT_AUTHOR_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
export GIT_COMMITTER_NAME="${GIT_AUTHOR_NAME}"
export GIT_COMMITTER_EMAIL="${GIT_AUTHOR_EMAIL}"

cd "${workdir}"
mkdir -p .github
cat > "${keepalive_file}" <<EOF
# Timestamp refreshed so GitHub does not disable scheduled documentation publishing.
$(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF
git add "${keepalive_file}"
git commit -m "Keep scheduled documentation publishing active."
ssh-keyscan -t ed25519 github.com > "${known_hosts}" 2>/dev/null
GIT_SSH_COMMAND="ssh -i ${key_file} -o IdentitiesOnly=yes -o UserKnownHostsFile=${known_hosts}" \
  git push "git@github.com:${GITHUB_REPOSITORY}.git" "HEAD:${default_branch}"
echo "Pushed activity commit to ${default_branch}."
