#!/bin/bash

# Stop on error
set -e

# Preserve chosen user per-app or full app-control permissions by default.
# Only use --reset-accessibility for a deliberate permission-onboarding test.
RESET_ACCESSIBILITY=false
if [ "${1:-}" = "--reset-accessibility" ]; then
    RESET_ACCESSIBILITY=true
elif [ "$#" -gt 0 ]; then
    echo "Usage: $0 [--reset-accessibility]" >&2
    exit 2
fi

# Project root directory
PROJECT_ROOT="."
BUILD_DIR="${PROJECT_ROOT}/build"
DERIVED_DATA_DIR="${BUILD_DIR}/DerivedData"
APP_NAME="Quitty.app"
BUILT_APP_PATH="${DERIVED_DATA_DIR}/Build/Products/Release/${APP_NAME}"
BUNDLE_ID="com.ct106.quitty"
INSTALL_PATH="/Applications/${APP_NAME}"

echo "🚀 Starting build for ${APP_NAME}..."

# 1. Clean old build files
if [ -d "${BUILD_DIR}" ]; then
    echo "🧹 Cleaning old build directory... (Skipped for debugging)"
    # rm -rf "${BUILD_DIR}"
fi

# 2. Run permission safety regression and compilation
echo "🧪 Testing app-control permission safety..."
python3 scripts/test-permission-safety.py
echo "🏗️ Compiling Release version..."
xcodebuild -project "${PROJECT_ROOT}/Quitty.xcodeproj" \
           -scheme "Quitty" \
           -configuration "Release" \
           -destination "platform=macOS,arch=arm64" \
           -derivedDataPath "${DERIVED_DATA_DIR}" \
           -allowProvisioningUpdates \
           build > /dev/null

if [ $? -eq 0 ]; then
    echo "✅ Compilation successful!"
else
    echo "❌ Compilation failed, please check errors."
    exit 1
fi

# 3. Check generated App
if [ ! -d "${BUILT_APP_PATH}" ]; then
    echo "❌ ${APP_NAME} not found in build directory"
    exit 1
fi

# 4. Move to /Applications
echo "📦 Installing to system Applications folder (${INSTALL_PATH})..."

# Terminate running instance if any
echo "🛑 Stopping any running instance of Quitty..."
pkill -x "Quitty" || true

# Wait for process to disappear
MAX_RETRIES=10
RETRY=0
while pgrep -x "Quitty" > /dev/null && [ $RETRY -lt $MAX_RETRIES ]; do
    echo "⏳ Waiting for Quitty to stop... ($RETRY/$MAX_RETRIES)"
    sleep 0.5
    RETRY=$((RETRY+1))
done

# If already exists, remove first
if [ -d "${INSTALL_PATH}" ]; then
    echo "♻️ Replacing old version..."
    rm -rf "${INSTALL_PATH}"
fi

# Do not revoke existing grants during a normal development install.
if [ "${RESET_ACCESSIBILITY}" = "true" ]; then
    echo "🔐 Resetting Accessibility permissions (explicit onboarding test)..."
    tccutil reset Accessibility "${BUNDLE_ID}" || true
fi

cp -R "${BUILT_APP_PATH}" "${INSTALL_PATH}"

# Clear quarantine and fix permissions for local testing
xattr -cr "${INSTALL_PATH}"

echo "🚀 Launching ${APP_NAME}..."
# Give Launch Services a moment to register the new bundle
sleep 1
open "${INSTALL_PATH}"

echo "🎉 Installation complete!"
