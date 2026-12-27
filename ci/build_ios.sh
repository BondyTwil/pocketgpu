#!/bin/bash
# Build unsigned RpcServer-Ethernet.ipa (Vulkan GPU RPC over direct Ethernet using MoltenVK).
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version

# Download MoltenVK v1.4.2 static library + headers for iOS/iPadOS arm64.
if [ ! -d MoltenVK ]; then
    curl -sSL -o mvk.tar https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-ios.tar
    tar xf mvk.tar
    rm -f mvk.tar
fi
ls -la MoltenVK/MoltenVK/static/MoltenVK.xcframework/ios-arm64

if ! command -v xcodegen > /dev/null; then
    curl -sSL -o xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/download/2.45.4/xcodegen.zip
    unzip -qo xcodegen.zip -d xcodegen_bin
    export PATH="$PWD/xcodegen_bin/xcodegen/bin:$PATH"
fi
xcodegen --version
xcodegen generate

set -o pipefail
if ! xcodebuild -project RpcServer.xcodeproj -scheme RpcServer -configuration Release \
    -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath dd \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build > build.log 2>&1; then
    grep -n -E "error:|undefined symbol|ld:" build.log | head -80 || true
    tail -50 build.log
    exit 1
fi
tail -40 build.log

rm -rf Payload RpcServer-Ethernet.ipa
mkdir -p Payload && cp -R dd/Build/Products/Release-iphoneos/RpcServer.app Payload/
codesign -f -s - --entitlements Sources/RpcServer.entitlements Payload/RpcServer.app
codesign -d --entitlements - Payload/RpcServer.app
zip -qry RpcServer-Ethernet.ipa Payload
ls -la RpcServer-Ethernet.ipa
