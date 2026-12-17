#!/usr/bin/env bash

set -e

# Ensure we are in a git repo
git rev-parse --is-inside-work-tree > /dev/null

CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD)

echo "Current branch: $CURRENT_BRANCH"

# Stop if already on dev
if [ "$CURRENT_BRANCH" = "dev" ]; then
  echo "⚠️ You are currently on 'dev'. Aborting to avoid overwriting dev."
  exit 1
fi

echo "Fetching latest origin/dev..."
git fetch origin

echo "Hard resetting $CURRENT_BRANCH to origin/dev..."
git reset --hard origin/dev

echo "Force pushing $CURRENT_BRANCH to remote..."
git push --force origin "$CURRENT_BRANCH"

echo "Done. $CURRENT_BRANCH is now synced with origin/dev and force-pushed."