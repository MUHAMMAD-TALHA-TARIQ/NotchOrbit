#!/bin/bash
# Builds "NotchOrbitMic.driver": a CoreAudio loopback driver that shows other apps one
# microphone called "Notch Orbit Mic". NotchOrbit plays the changed voice into the
# driver's hidden output device ("Notch Orbit Mic Feed"); the microphone carries it.
#
# The driver is BlackHole (https://github.com/ExistentialAudio/BlackHole, GPL-3.0) at a
# pinned tag, built with its documented build-time options, plus one patch: the device
# reports the USB transport type instead of "virtual", because some call apps (WhatsApp)
# leave virtual devices out of their microphone list.
#
# Licence: the result is a GPL-3.0 work. Building it for your own Mac is fine; shipping it
# with NotchOrbit needs a licence from Existential Audio (see BlackHole's README).
#
# Nothing here installs anything. See install-driver.sh.
set -euo pipefail
cd "$(dirname "$0")"

TAG=v0.7.1
COMMIT=e2b22aaaba4e507a097131704bf96dabc004d9cf
WORK=build
SRC=$WORK/BlackHole

mkdir -p "$WORK"
if [ ! -d "$SRC/.git" ]; then
  git clone --depth 1 --branch "$TAG" https://github.com/ExistentialAudio/BlackHole.git "$SRC"
fi
git -C "$SRC" checkout -q -- .
[ "$(git -C "$SRC" rev-parse HEAD)" = "$COMMIT" ] || { echo "BlackHole source is not the pinned commit $COMMIT" >&2; exit 1; }

# The one source change: a build-time transport type for the devices (not the box).
/usr/bin/sed -i '' '/BlackHole_GetDevicePropertyData: not enough space for the return value of kAudioDevicePropertyTransportType for the device/{n;s/kAudioDeviceTransportTypeVirtual/kDevice_TransportType/;}' "$SRC/BlackHole/BlackHole.c"
grep -q 'outData) = kDevice_TransportType;' "$SRC/BlackHole/BlackHole.c" || { echo "transport patch did not apply" >&2; exit 1; }

BUNDLE_ID=com.talha.NotchOrbit.MicDriver
rm -rf "$WORK/out"
xcodebuild -project "$SRC/BlackHole.xcodeproj" -target BlackHole -configuration Release \
  CONFIGURATION_BUILD_DIR="$PWD/$WORK/out" SYMROOT="$PWD/$WORK/sym" OBJROOT="$PWD/$WORK/obj" \
  PRODUCT_NAME=NotchOrbitMic PRODUCT_BUNDLE_IDENTIFIER=$BUNDLE_ID \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= MACOSX_DEPLOYMENT_TARGET=13.0 \
  GCC_PREPROCESSOR_DEFINITIONS='$GCC_PREPROCESSOR_DEFINITIONS
  kDriver_Name=\"NotchOrbitMic\"
  kPlugIn_BundleID=\"'$BUNDLE_ID'\"
  kHas_Driver_Name_Format=false
  kDevice_Name=\"Notch\ Orbit\ Mic\"
  kDevice2_Name=\"Notch\ Orbit\ Mic\ Feed\"
  kManufacturer_Name=\"NotchOrbit\"
  kDevice_HasOutput=false
  kDevice2_HasInput=false
  kDevice2_IsHidden=true
  kDevice_TransportType=kAudioDeviceTransportTypeUSB
  kSampleRates=44100,48000' \
  | grep -E "error|warning: |BUILD (SUCCEEDED|FAILED)" || true

[ -d "$WORK/out/NotchOrbitMic.driver" ] || { echo "build failed" >&2; exit 1; }
codesign --verify --verbose=1 "$WORK/out/NotchOrbitMic.driver"
echo "Built $PWD/$WORK/out/NotchOrbitMic.driver"
