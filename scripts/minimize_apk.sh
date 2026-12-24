#!/usr/bin/env bash
# Minimize a Flutter release APK by stripping debug/symbol sections from the
# bundled native libraries (libflutter.so, libapp.so, ...) and re-signing it.
#
# Usage: scripts/minimize_apk.sh [path/to/app-release.apk]
#   The default path is build/app/outputs/flutter-apk/app-release.apk.
set -euo pipefail

APK="${1:-build/app/outputs/flutter-apk/app-release.apk}"

# Locate llvm-strip (from the Android NDK) and apksigner (from the SDK).
LLVM_STRIP="${PREFIX:-/data/data/com.termux/files/usr}/opt/android-ndk/toolchains/llvm/prebuilt/linux-arm64/bin/llvm-strip"
if [ ! -x "$LLVM_STRIP" ]; then
  for d in "${PREFIX:-/data/data/com.termux/files/usr}"/opt/android-ndk/toolchains/llvm/prebuilt/*/bin/llvm-strip; do
    LLVM_STRIP="$d"
    break
  done
fi
if [ ! -x "$LLVM_STRIP" ]; then
  echo "llvm-strip not found" >&2
  exit 1
fi

APK_SIGNER=""
for d in "${PREFIX:-/data/data/com.termux/files/usr}"/opt/android-sdk/build-tools/*/; do
  if [ -x "$d/apksigner" ]; then
    APK_SIGNER="$d/apksigner"
    break
  fi
done
if [ -z "$APK_SIGNER" ]; then
  echo "apksigner not found" >&2
  exit 1
fi

KEYSTORE="${HOME}/.android/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
  echo "debug keystore not found at $KEYSTORE" >&2
  exit 1
fi

command -v unzip >/dev/null || { echo "unzip is required" >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Extract the APK so the native libraries can be rewritten in place.
unzip -q "$APK" -d "$TMP"

# Strip debug/symbol sections from every bundled .so file.
find "$TMP" -type f -name "*.so" | while read -r so; do
  "$LLVM_STRIP" --strip-all "$so"
done

# Repack the APK, substituting the stripped .so files for the originals.
python3 - "$APK" "$TMP" <<'PY'
import os
import sys
import zipfile

apk_in = sys.argv[1]
extract_dir = sys.argv[2]
out = apk_in + ".min"

with zipfile.ZipFile(apk_in) as zin:
    infos = zin.infolist()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zout:
        for item in infos:
            src = os.path.join(extract_dir, item.filename)
            if os.path.isfile(src):
                with open(src, "rb") as f:
                    data = f.read()
            else:
                data = zin.read(item.filename)
            zout.writestr(item, data)
PY

# Re-sign the repacked APK (the build currently signs with debug keys).
"$APK_SIGNER" sign \
  --ks "$KEYSTORE" \
  --ks-key-alias androiddebugkey \
  --ks-pass pass:android \
  --key-pass pass:android \
  --out "$APK" "$APK.min"

rm -f "$APK.min"

echo "Minimized APK: $APK"
