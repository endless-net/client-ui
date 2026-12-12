#!/usr/bin/env bash
# Build the embedded engine from the pinned sources on Linux with Android NDK r28c.
set -euo pipefail
app=$(cd "$(dirname "$0")/../.." && pwd)
dest="$app/android/app/src/main/jniLibs"
base=$(mktemp -d)
trap 'rm -rf -- "$base"' EXIT
cd "$base"
fetch() {
  local name=$1 source=$2 digest=$3
  curl -fsSL --retry 3 --max-time 480 --proto '=https' --proto-redir '=https' \
    "https://codeload.github.com/$source" -o "$name.tgz"
  echo "$digest  $name.tgz" | sha256sum --check
  mkdir "$name"
  tar xzf "$name.tgz" -C "$name" --strip-components=1
}
fetch FreeRDP FreeRDP/FreeRDP/tar.gz/fe1886e0d4a32b2570d7546c27cf47fb2b58973a 36b8bb82e0f0d82be476dbe0d9a371cd11dc32621bcffb7a051e5fd79b2d9d15
fetch openssl openssl/openssl/tar.gz/938b2b47eb2a7c2d12fd0f23aa14b560249883ca d02b6e969838d102887af8f3956e2710472dae2a070b4d943f5c76d1885a5672
licenses="$app/android/app/src/main/assets/rdp-licenses"
mkdir -p "$licenses"
cp FreeRDP/LICENSE "$licenses/FreeRDP.txt"
cp openssl/LICENSE.txt "$licenses/OpenSSL.txt"
export ANDROID_NDK_ROOT="$ANDROID_HOME/ndk/28.2.13676358"
export PATH="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
build() (
  local abi=$1 triple=$2 platform=$3
  local stage="$base/$abi" out="$base/build-$abi"
  mkdir -p "$stage" "$base/ssl-$abi"
  if [ ! -f "$stage/lib/libssl.a" ]; then
    cd "$base/ssl-$abi"
    "$base/openssl/Configure" "$platform" -D__ANDROID_API__=28 no-shared no-tests no-module no-apps no-docs -fPIC --prefix="$stage" --libdir=lib
    make -j6 build_libs
    make install_dev
  fi
  cd "$base"
  cmake -G Ninja -S FreeRDP -B "$out" -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$abi" -DANDROID_PLATFORM=android-28 -DCMAKE_BUILD_TYPE=Release -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
    -DCMAKE_INSTALL_PREFIX="$stage" -DCMAKE_PREFIX_PATH="$stage" -DOPENSSL_ROOT_DIR="$stage" \
    -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_TESTING=OFF \
    -DWITH_SAMPLE=OFF -DWITH_CLIENT_COMMON=OFF -DWITH_CLIENT=OFF -DWITH_SERVER=OFF \
    -DWITH_SERVER_INTERFACE=OFF -DWITH_CHANNELS=OFF -DWITH_WINPR_TOOLS=OFF \
    -DWITH_MANPAGES=OFF -DWITH_FFMPEG=OFF -DWITH_SWSCALE=OFF -DWITH_AAD=OFF \
    -DWITH_JSON_DISABLED=ON -DWITH_KRB5=OFF -DWITH_CUPS=OFF -DWITH_PCSC=OFF -DWITH_OPUS=OFF
  cmake --build "$out" -j6
  cmake --install "$out"
  local tools="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin"
  mkdir -p "$dest/$abi"
  "$tools/${triple}28-clang++" -std=c++17 -O2 -fPIC -shared -static-libstdc++ -fvisibility=hidden \
    -I"$stage/include/freerdp3" -I"$stage/include/winpr3" -I"$stage/include" \
    "$app/native/windows/rdp_bridge.cpp" "$app/native/android/rdp_certificate.cpp" "$app/native/android/documents.cpp" \
    -Wl,-z,defs,-z,max-page-size=16384 -Wl,--version-script="$app/native/android/exports.map" -L"$stage/lib" -Wl,--start-group \
    -lfreerdp3 -lwinpr3 -lssl -lcrypto -Wl,--end-group -lz -landroid -llog -ldl -lm \
    -o "$dest/$abi/libendlessnet_rdp.so"
  "$tools/llvm-nm" -D --defined-only "$dest/$abi/libendlessnet_rdp.so" | grep -E ' T JNI_OnLoad$'
  "$tools/llvm-strip" --strip-unneeded "$dest/$abi/libendlessnet_rdp.so"

)
build arm64-v8a aarch64-linux-android android-arm64
build x86_64 x86_64-linux-android android-x86_64
