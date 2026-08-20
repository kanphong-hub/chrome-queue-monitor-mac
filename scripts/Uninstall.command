#!/usr/bin/env bash
# Queue Monitor - Uninstaller
#
# Double-click this file in Finder to remove Queue Monitor from
# /Applications. Your saved data and backups are left untouched.
set -euo pipefail

APP_NAME="QueueMonitor.app"
DEST="/Applications/${APP_NAME}"
DATA_DIR="${HOME}/Library/Application Support/QueueMonitor"

echo "Queue Monitor - Uninstaller"
echo "-----------------------------------"

if [ -d "${DEST}" ]; then
  echo "Removing ${DEST}..."
  rm -rf "${DEST}"
  echo "Queue Monitor has been removed from your Applications folder."
else
  echo "Queue Monitor was not found in /Applications - nothing to remove."
fi

echo ""
echo "Your data and backups have NOT been deleted. They are kept here:"
echo "    ${DATA_DIR}"
echo ""
echo "If you want to delete that data as well, you can drag that folder to"
echo "the Trash yourself in Finder."
echo ""
echo "Done."
