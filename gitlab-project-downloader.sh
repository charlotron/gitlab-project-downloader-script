#!/bin/bash
set -e
shopt -s globstar nullglob

# ===== Message Function =====
message() {
  local COLOR_CODE=$1
  local RESET='\033[0m'
  echo -e "\033[38;5;${COLOR_CODE}m$2${RESET}" >&2
}

COLOR_BLUE=14
COLOR_GREEN=10
COLOR_RED=1
COLOR_LIGHT_GREY=15
COLOR_DARK_GREY=8
COLOR_YELLOW=11
COLOR_MAGENTA=207

IGNORED_PATTERNS=(
  ".env"
  "**/.env"
  "gradle/"
  "gradle/**"
  ".idea/"
  "**/.idea"
  "**/.idea/**"
  "package-lock.json"
)

message $COLOR_YELLOW "- Loading environment variables"
if [ ! -f ~/.gitlab-project-downloader-script.env ]; then
  message $COLOR_RED "-- Error: File ~/.gitlab-project-downloader-script.env not found"
  echo -e "\nExample content for gitlab-project-downloader-script.env:\n"
  echo "GITLAB_TOKEN=your_private_token"
  echo "GITLAB_USR=your_username"
  echo "GITLAB_BASE_URL=https://gitlab.com"
  exit 1
fi
source ~/.gitlab-project-downloader-script.env

GITLAB_BASE_URL="${GITLAB_BASE_URL%/}"
BASE_URL="$GITLAB_BASE_URL/api/v4"
ROOT_DIR="."
mkdir -p "$ROOT_DIR"
cd "$ROOT_DIR"

get_default_branch() {
  local branch
  branch=$(git remote show origin 2>/dev/null | awk '/HEAD branch/ {print $NF}')
  if [ -z "$branch" ]; then
    if git show-ref --verify --quiet refs/heads/master; then
      branch="master"
    elif git show-ref --verify --quiet refs/heads/main; then
      branch="main"
    else
      branch=""
    fi
  fi
  echo "$branch"
}

has_uncommitted_changes() {
  [[ -n $(git status --porcelain) ]]
}

has_commits() {
  git rev-parse --verify HEAD >/dev/null 2>&1
}

update_repo() {
  git fetch origin --prune
  if ! has_commits; then
    message $COLOR_YELLOW "---- No commits in repo, skipping checkout and pull"
    return
  fi

  local branches_to_update
  branches_to_update=$(git branch -r | grep -E -i 'origin/(master|main|demo)' | grep -v 'HEAD ->' | sed 's|origin/||')

  for branch in $branches_to_update; do
    if git show-ref --verify --quiet "refs/heads/$branch"; then
      git checkout "$branch"
      git pull origin "$branch"
    else
      git checkout "$branch" || git checkout -b "$branch" "origin/$branch"
    fi
  done

  local def_branch
  def_branch=$(get_default_branch)
  if [ -n "$def_branch" ]; then
    git checkout "$def_branch" > /dev/null 2>&1 || true
  fi
}

handle_existing_repo() {
  local LOCAL_PATH=$1
  cd "$LOCAL_PATH"
  if has_uncommitted_changes; then
    message $COLOR_RED "---- Skipping update: uncommitted changes in $LOCAL_PATH"
  else
    if has_commits; then
      update_repo
    else
      message $COLOR_YELLOW "---- Repo $LOCAL_PATH has no commits, skipping update"
    fi
  fi
  cd - > /dev/null
}

git_clone() {
  local PROJECT_PATH_WITH_NAMESPACE=$1
  local REPO_URL=$2
  local LOCAL_PATH="$PROJECT_PATH_WITH_NAMESPACE"
  if [ ! -d "$LOCAL_PATH" ]; then
    message $COLOR_GREEN "--- Cloning new repo into: $LOCAL_PATH"
    mkdir -p "$(dirname "$LOCAL_PATH")"
    git clone "$REPO_URL" "$LOCAL_PATH" > /dev/null 2>&1
    cd "$LOCAL_PATH"
    if has_commits; then
      local def_branch
      def_branch=$(get_default_branch)
      if [ -n "$def_branch" ]; then
        git checkout "$def_branch" > /dev/null 2>&1 || true
      else
        message $COLOR_YELLOW "---- Warning: no default branch found for $LOCAL_PATH"
      fi
    else
      message $COLOR_YELLOW "---- Cloned repo $LOCAL_PATH has no commits yet"
    fi
    cd - > /dev/null
  else
    message $COLOR_DARK_GREY "--- Checking downloaded repo status: $LOCAL_PATH"
    handle_existing_repo "$LOCAL_PATH"
  fi
}

main() {
  local PAGE=1
  local PER_PAGE=100
  message $COLOR_YELLOW "- Fetching all accessible projects"
  while true; do
    local RESPONSE=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" \
      "$BASE_URL/projects?membership=true&simple=false&per_page=$PER_PAGE&page=$PAGE")

    local PROJECT_COUNT
    PROJECT_COUNT=$(echo "$RESPONSE" | jq length)
    if [[ "$PROJECT_COUNT" -eq 0 ]]; then
      message $COLOR_YELLOW "-- No more projects found on page $PAGE"
      break
    fi

    echo "$RESPONSE" | jq -c '.[]' | while read -r project; do
      local PATH_WITH_NAMESPACE
      PATH_WITH_NAMESPACE=$(echo "$project" | jq -r '.path_with_namespace')
      local HTTPS_URL
      HTTPS_URL=$(echo "$project" | jq -r '.http_url_to_repo')

      local AUTH_REPO_URL="${HTTPS_URL/https:\/\//https:\/\/$GITLAB_USR:$GITLAB_TOKEN@}"

      git_clone "$PATH_WITH_NAMESPACE" "$AUTH_REPO_URL"
    done

    PAGE=$((PAGE + 1))
  done
  message $COLOR_GREEN "- All accessible projects cloned and updated successfully"
}

main
