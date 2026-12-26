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
for d in $(ls -d "${PREFIX:-/data/data/com.termux/files/usr}"/opt/android-sdk/build-tools/*/ 2>/dev/null | sort -Vr); do
  if [ -x "$d/apksigner" ] && "$d/apksigner" --version >/dev/null 2>&1; then
    APK_SIGNER="$d/apksigner"
    break
  fi
done
if [ -z "$APK_SIGNER" ]; then
  echo "apksigner not found" >&2
  exit 1
fi

KEY_PROPS="${KEY_PROPS:-android/key.properties}"
if [ -f "$KEY_PROPS" ]; then
  read_prop() {
    grep -E "^${1}=" "$KEY_PROPS" | head -n1 | cut -d'=' -f2- | tr -d '\r'
  }
  KEYSTORE="$(read_prop storeFile)"
  KEY_ALIAS="$(read_prop keyAlias)"
  STORE_PASS="$(read_prop storePassword)"
  KEY_PASS="$(read_prop keyPassword)"
  if [ -z "$KEYSTORE" ] || [ ! -f "$KEYSTORE" ]; then
    echo "release keystore not found at ${KEYSTORE:-<empty>}" >&2
    exit 1
  fi
  if [ -z "$KEY_ALIAS" ] || [ -z "$STORE_PASS" ] || [ -z "$KEY_PASS" ]; then
    echo "missing signing fields in $KEY_PROPS" >&2
    exit 1
  fi
else
  KEYSTORE="${HOME}/.android/debug.keystore"
  KEY_ALIAS="androiddebugkey"
  STORE_PASS="android"
  KEY_PASS="android"
  if [ ! -f "$KEYSTORE" ]; then
    echo "debug keystore not found at $KEYSTORE" >&2
    exit 1
  fi
fi

ZIPALIGN=""
for d in $(ls -d "${PREFIX:-/data/data/com.termux/files/usr}"/opt/android-sdk/build-tools/*/ 2>/dev/null | sort -Vr); do
  if [ -x "$d/zipalign" ]; then
    case "$(file -b "$d/zipalign" 2>/dev/null || true)" in
      *x86-64*|*x86_64*|*Intel*) continue ;;
    esac
    ZIPALIGN="$d/zipalign"
    break
  fi
done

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
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zout:
        for item in infos:
            src = os.path.join(extract_dir, item.filename)
            if os.path.isfile(src):
                with open(src, "rb") as f:
                    data = f.read()
            else:
                data = zin.read(item.filename)
            zout.writestr(item, data)
PY

TO_SIGN="$APK.min"
if [ -n "$ZIPALIGN" ]; then
  "$ZIPALIGN" -p -f 4 "$APK.min" "$APK.aligned"
  rm -f "$APK.min"
  TO_SIGN="$APK.aligned"
fi

# Re-sign the repacked APK using release credentials from android/key.properties
# (falling back to debug keystore only when key.properties is absent).
"$APK_SIGNER" sign \
  --ks "$KEYSTORE" \
  --ks-key-alias "$KEY_ALIAS" \
  --ks-pass "pass:$STORE_PASS" \
  --key-pass "pass:$KEY_PASS" \
  --out "$APK" "$TO_SIGN"

rm -f "$APK.min" "$APK.aligned"

echo "Minimized APK: $APK"
