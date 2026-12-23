#!/bin/bash
# Installs the driver built by build-driver.sh so that apps list one microphone called
# "Notch Orbit Mic". Asks for an administrator password (sudo). Core Audio is restarted,
# so all sound on the Mac drops for a second or two and running calls may lose their
# microphone: run it when you are not on a call.
#
#   ./install-driver.sh                     install (or update) the driver
#   ./install-driver.sh --remove-blackhole  also remove BlackHole 2ch, so only one entry is left
#   ./install-driver.sh --uninstall         remove the driver again
set -euo pipefail
cd "$(dirname "$0")"

HAL=/Library/Audio/Plug-Ins/HAL
SRC=build/out/NotchOrbitMic.driver
DEST=$HAL/NotchOrbitMic.driver

case "${1:-}" in
  --uninstall)
    sudo rm -rf "$DEST"
    ;;
  ""|--remove-blackhole)
    [ -d "$SRC" ] || { echo "Nothing to install: run ./build-driver.sh first." >&2; exit 1; }
    codesign --verify "$SRC"
    sudo rm -rf "$DEST"
    sudo cp -R "$SRC" "$DEST"
    sudo chown -R root:wheel "$DEST"
    if [ "${1:-}" = "--remove-blackhole" ]; then sudo rm -rf "$HAL/BlackHole2ch.driver"; fi
    ;;
  *)
    echo "usage: $0 [--remove-blackhole | --uninstall]" >&2; exit 2
    ;;
esac

# Core Audio only looks for drivers when it starts; macOS starts it again by itself.
sudo killall -9 coreaudiod || echo "Couldn't restart Core Audio; restart the Mac to finish."
echo "Done. Quit and reopen NotchOrbit."
