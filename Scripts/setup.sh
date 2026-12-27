#!/usr/bin/env sh

# Fix permissions for scripts.
echo "Fixing scripts..."
chmod +x Scripts/*.sh

# Configure Zed integration if xcode-build-server is installed.
if command -v xcode-build-server >/dev/null 2>&1; then
  echo "Configuring Zed integration..."

  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
  if ! output=$(xcode-build-server config -project CarDashboard.xcodeproj \
    -scheme CarDashboard 2>&1); then
    echo "$output" >&2
    exit 1
  fi

  # SourceKit needs compiler settings from a build that includes both test targets.
  if ! output=$(Scripts/build.sh 2>&1); then
    echo "$output" >&2
    exit 1
  fi
fi
