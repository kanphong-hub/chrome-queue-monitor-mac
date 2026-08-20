#!/usr/bin/env bash
# Queue Monitor - Installer
#
# Double-click this file in Finder to install Queue Monitor into
# /Applications. Safe to run more than once.
set -euo pipefail

APP_NAME="QueueMonitor.app"
DEST="/Applications/${APP_NAME}"

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Queue Monitor - Installer"
echo "---------------------------------"

install_app() {
  local src="$1"
  echo "Found app bundle at: ${src}"

  if [ -d "${DEST}" ]; then
    echo "Removing previous installed copy..."
    rm -rf "${DEST}"
  fi

  echo "Copying to /Applications..."
  cp -R "${src}" "${DEST}"

  echo "Removing macOS quarantine flag so Gatekeeper does not block it..."
  xattr -dr com.apple.quarantine "${DEST}" 2>/dev/null || true

  if ! codesign -dv "${DEST}" >/dev/null 2>&1; then
    echo "Applying an ad-hoc signature..."
    codesign --force --deep --sign - "${DEST}" 2>/dev/null || true
  fi

  echo ""
  echo "Done - open it from your Applications folder."
}

# 1) Look beside this script, then one level up, for a prebuilt app.
CANDIDATE_APP=""
if [ -d "${DIR}/${APP_NAME}" ]; then
  CANDIDATE_APP="${DIR}/${APP_NAME}"
elif [ -d "${DIR}/../${APP_NAME}" ]; then
  CANDIDATE_APP="${DIR}/../${APP_NAME}"
fi

if [ -n "${CANDIDATE_APP}" ]; then
  install_app "${CANDIDATE_APP}"
  exit 0
fi

echo "No prebuilt ${APP_NAME} was found next to this installer."

# 2) Otherwise, try to build it from source with Xcode command line tools.
if command -v xcodebuild >/dev/null 2>&1; then
  PROJECT_DIR="$(cd "${DIR}/.." && pwd)"
  PROJECT_PATH="${PROJECT_DIR}/QueueMonitor.xcodeproj"

  if [ -d "${PROJECT_PATH}" ]; then
    echo "Building Queue Monitor from source. This may take a few minutes..."
    BUILD_DIR="$(mktemp -d)"

    xcodebuild \
      -project "${PROJECT_PATH}" \
      -scheme "QueueMonitor" \
      -configuration Release \
      -destination "platform=macOS" \
      -derivedDataPath "${BUILD_DIR}" \
      CODE_SIGN_IDENTITY="-" \
      CODE_SIGNING_REQUIRED=NO \
      CODE_SIGNING_ALLOWED=NO \
      build

    BUILT_APP="${BUILD_DIR}/Build/Products/Release/${APP_NAME}"

    if [ -d "${BUILT_APP}" ]; then
      install_app "${BUILT_APP}"
      rm -rf "${BUILD_DIR}"
      exit 0
    else
      echo "Build finished but ${APP_NAME} was not found. Please contact support."
      rm -rf "${BUILD_DIR}"
      exit 1
    fi
  else
    echo "Could not find QueueMonitor.xcodeproj at: ${PROJECT_PATH}"
    exit 1
  fi
fi

# 3) Nothing we can do - guide the user.
echo ""
echo "Queue Monitor could not be installed automatically because"
echo "no ready-made app was found and Xcode's build tools are not installed."
echo ""
echo "To fix this, open Terminal and run:"
echo "    xcode-select --install"
echo ""
echo "Then double-click this installer again."
exit 1
