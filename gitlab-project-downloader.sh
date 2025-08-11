#!/bin/bash
set -e
shopt -s globstar nullglob

# ===== Message Function =====
message() {
  local COLOR=$(tput setaf $1)
  local RESET=$(tput sgr0)
  echo -e "${COLOR}$2${RESET}" >&2
}

# ===== Color Definitions =====
COLOR_BLUE=14
COLOR_GREEN=10
COLOR_RED=1
COLOR_LIGHT_GREY=15
COLOR_DARK_GREY=8
COLOR_YELLOW=11
COLOR_MAGENTA=207

# ===== Ignored patterns (glob syntax) =====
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

# ===== Load environment =====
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

# Normalize base URL (remove trailing slash)
GITLAB_BASE_URL="${GITLAB_BASE_URL%/}"

BASE_URL="$GITLAB_BASE_URL/api/v4"

ROOT_DIR="."
mkdir -p "$ROOT_DIR"
cd "$ROOT_DIR"

# ===== Utility Functions =====

# Detect default branch from origin
get_default_branch() {
  git remote show origin | awk '/HEAD branch/ {print $NF}'
}

# Check if the repository has only ignored changes
is_repo_clean() {
  local status_output
  status_output=$(git status --porcelain)
  if [ -z "$status_output" ]; then return 0; fi

  local non_ignored_files=()
  while IFS= read -r line; do
    local filepath
    filepath=$(echo "$line" | sed 's/^.. //')
    if git check-ignore --quiet "$filepath"; then continue; fi

    local ignore=false
    for pattern in "${IGNORED_PATTERNS[@]}"; do
      if [[ "$filepath" == $pattern ]]; then
        ignore=true
        break
      fi
    done
    if [ "$ignore" = false ]; then
      non_ignored_files+=("$filepath")
    fi
  done <<< "$status_output"

  if [ "${#non_ignored_files[@]}" -eq 0 ]; then
    return 0
  else
    message $COLOR_RED "---- Uncommitted non-ignored changes:"
    for f in "${non_ignored_files[@]}"; do
      message $COLOR_RED "     - $f"
    done
    return 1
  fi
}

# Check if the repository has any commits
has_commits() {
  if git rev-parse --verify HEAD >/dev/null 2>&1; then return 0; else return 1; fi
}

# Update the repository (checkout default branch and pull)
update_repo() {
  local default_branch
  default_branch=$(get_default_branch)
  git fetch origin > /dev/null 2>&1
  git checkout "$default_branch" > /dev/null 2>&1
  local local_commit remote_commit
  local_commit=$(git rev-parse "$default_branch")
  remote_commit=$(git rev-parse "origin/$default_branch")
  if [ "$local_commit" != "$remote_commit" ]; then
    message $COLOR_GREEN "---- Pulling latest changes in $default_branch"
    git pull origin "$default_branch" > /dev/null 2>&1
  fi
}

# Handle an existing repository (check if clean and update)
handle_existing_repo() {
  local LOCAL_PATH=$1
  cd "$LOCAL_PATH"
  if has_commits; then
    if is_repo_clean; then
      update_repo
    else
      message $COLOR_RED "---- Skipping update: uncommitted changes in $LOCAL_PATH"
    fi
  else
    message $COLOR_YELLOW "---- Repository $LOCAL_PATH has no commits yet"
  fi
  cd - > /dev/null
}

# Clone or update repository
git_clone() {
  local PROJECT_PATH_WITH_NAMESPACE=$1
  local REPO_URL=$2
  local LOCAL_PATH="$PROJECT_PATH_WITH_NAMESPACE"
  if [ ! -d "$LOCAL_PATH" ]; then
    message $COLOR_GREEN "--- Cloning new repo into: $LOCAL_PATH"
    mkdir -p "$(dirname "$LOCAL_PATH")"
    git clone "$REPO_URL" "$LOCAL_PATH" > /dev/null 2>&1
    cd "$LOCAL_PATH"
    git checkout "$(get_default_branch)" > /dev/null 2>&1
    cd - > /dev/null
  else
    message $COLOR_DARK_GREY "--- Checking downloaded repo status: $LOCAL_PATH"
    handle_existing_repo "$LOCAL_PATH"
  fi
}

# ===== Main =====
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

      # Add credentials to repository URL
      local AUTH_REPO_URL="${HTTPS_URL/https:\/\//https:\/\/$GITLAB_USR:$GITLAB_TOKEN@}"

      git_clone "$PATH_WITH_NAMESPACE" "$AUTH_REPO_URL"
    done

    PAGE=$((PAGE + 1))
  done
  message $COLOR_GREEN "- All accessible projects cloned and updated successfully"
}

main
