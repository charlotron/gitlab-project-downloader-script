
# GitLab Projects Downloader

## Overview

This script clones or updates **all GitLab repositories** you have access to across all groups and namespaces, preserving their directory structure.

It supports both public GitLab instances (like gitlab.com) and private GitLab instances.

---

## Prerequisites

- `bash`
- `git`
- `curl`
- `jq`

Make sure all are installed and available in your PATH.

---

## Setup

1. **Create the environment file**

Create a file in your home directory named `gitlab-project-downloader-script.env` with the following content:

```bash
GITLAB_TOKEN=your_private_token
GITLAB_USR=your_username
GITLAB_BASE_URL=https://gitlab.com
```

- `GITLAB_TOKEN`: Your GitLab personal access token.
- `GITLAB_USR`: Your GitLab username.
- `GITLAB_BASE_URL`: URL of your GitLab instance (use `https://gitlab.com` for public).

Example `.env` file is provided as `gitlab-project-downloader-script.env.sample`.

---

## Obtaining a Personal Access Token

### GitLab.com

1. Log in to your GitLab account.
2. Go to **User Settings** > **Access Tokens**.
3. Create a new token with the scopes:
    - `read_api`
    - `read_repository`
4. Copy the generated token and put it in your `.env` file.

### Private GitLab

Check with your GitLab administrator or follow similar steps on your private instance.

---

## Usage

1. Make sure the script has execution permissions:

```bash
chmod +x gitlab-project-downloader.sh
```

2. Run the script:

```bash
./gitlab-project-downloader.sh
```

The script will create directories and clone all accessible projects preserving namespaces, or update them if they already exist and have no uncommitted changes.

---

## Notes

- The script skips repos with uncommitted changes.
- It preserves the directory structure according to the GitLab project namespace.
- Supports pagination and fetches all your projects even if you belong to multiple groups.
