#!/usr/bin/env bash
set -e

REPO="${OBSERVE_REPO:-jes14/observe-binaries}"
INSTALL_DIR="${INSTALL_DIR:-/usr/local/bin}"

echo "=================================================="
echo "    Observe CLI Installer"
echo "=================================================="

# 1. Detect OS and architecture
OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH="$(uname -m)"

case "$ARCH" in
  x86_64|amd64)
    ARCH="amd64"
    ;;
  aarch64|arm64)
    ARCH="arm64"
    ;;
  *)
    echo "Error: Unsupported architecture: $ARCH"
    exit 1
    ;;
esac

case "$OS" in
  linux|darwin)
    ;;
  *)
    echo "Error: Unsupported operating system: $OS"
    exit 1
    ;;
esac

echo "[*] Detected platform: ${OS}/${ARCH}"

# 2. Check existing installed version
CURRENT_VER=""
if command -v observe >/dev/null 2>&1; then
  CURRENT_VER="$(observe version 2>/dev/null | awk '{print $3}' || echo '')"
  if [ -n "$CURRENT_VER" ]; then
    echo "[*] Current installed version: $CURRENT_VER"
  fi
fi

# 3. Fetch latest release info from GitHub
echo "[*] Fetching latest release from GitHub ($REPO)..."
AUTH_HEADER=()
if [ -n "$GITHUB_TOKEN" ]; then
  AUTH_HEADER=(-H "Authorization: token $GITHUB_TOKEN")
elif [ -n "$GH_TOKEN" ]; then
  AUTH_HEADER=(-H "Authorization: token $GH_TOKEN")
fi

LATEST_JSON="$(curl -sSL "${AUTH_HEADER[@]}" "https://api.github.com/repos/${REPO}/releases/latest" || echo "")"

TAG_NAME="$(echo "$LATEST_JSON" | grep -m1 '"tag_name":' | sed -E 's/.*"tag_name": "([^"]+)".*/\1/' || echo "")"
if [ -z "$TAG_NAME" ]; then
  echo "Warning: Could not fetch latest release tag from API. Using fallback/manual install advice."
  echo "Please check if repository '$REPO' has a public release or provide GITHUB_TOKEN."
  exit 1
fi

echo "[*] Latest release tag: $TAG_NAME"

if [ "$CURRENT_VER" = "$TAG_NAME" ] || [ "v$CURRENT_VER" = "$TAG_NAME" ]; then
  echo "[+] Observe CLI is already up-to-date ($TAG_NAME)."
  exit 0
fi

# 4. Construct download URL and fetch binary archive
VER_CLEAN="${TAG_NAME#v}"
ARCHIVE_NAME="observe_${VER_CLEAN}_${OS}_${ARCH}.tar.gz"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Private repo asset download via API if token exists, else public URL download
if [ -n "$GITHUB_TOKEN" ] || [ -n "$GH_TOKEN" ]; then
  ASSET_ID="$(echo "$LATEST_JSON" | grep -B 2 -A 3 "\"name\": \"$ARCHIVE_NAME\"" | grep -m1 '"id":' | sed -E 's/.*"id": ([0-9]+).*/\1/' || echo "")"
  if [ -n "$ASSET_ID" ]; then
    DOWNLOAD_URL="https://api.github.com/repos/${REPO}/releases/assets/${ASSET_ID}"
    echo "[*] Downloading $ARCHIVE_NAME from API asset #$ASSET_ID ..."
    if ! curl -sSL -f "${AUTH_HEADER[@]}" -H "Accept: application/octet-stream" "$DOWNLOAD_URL" -o "$TMP_DIR/$ARCHIVE_NAME"; then
      echo "Error: Download failed!"
      exit 1
    fi
  else
    DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG_NAME}/${ARCHIVE_NAME}"
    echo "[*] Downloading $ARCHIVE_NAME from $DOWNLOAD_URL ..."
    curl -sSL -f "${AUTH_HEADER[@]}" -L "$DOWNLOAD_URL" -o "$TMP_DIR/$ARCHIVE_NAME"
  fi
else
  DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG_NAME}/${ARCHIVE_NAME}"
  echo "[*] Downloading $ARCHIVE_NAME from $DOWNLOAD_URL ..."
  if ! curl -sSL -f "$DOWNLOAD_URL" -o "$TMP_DIR/$ARCHIVE_NAME"; then
    echo "Error: Download failed! Please verify that $ARCHIVE_NAME exists in the release assets."
    exit 1
  fi
fi

echo "[*] Extracting archive..."
tar -xzf "$TMP_DIR/$ARCHIVE_NAME" -C "$TMP_DIR"

# 5. Install binary
if [ ! -f "$TMP_DIR/observe" ]; then
  echo "Error: 'observe' binary not found inside archive."
  exit 1
fi

chmod +x "$TMP_DIR/observe"

echo "[*] Installing to $INSTALL_DIR ..."
if [ -w "$INSTALL_DIR" ]; then
  mv "$TMP_DIR/observe" "$INSTALL_DIR/observe"
else
  echo "[!] sudo privileges required to install to $INSTALL_DIR"
  sudo mv "$TMP_DIR/observe" "$INSTALL_DIR/observe"
fi

echo "=================================================="
echo "    Success! Observe CLI installed successfully."
echo "=================================================="
observe version
