#!/bin/bash
# Point SwiftBar at the chezmoi-managed plugin folder (~/.config/swiftbar) and
# start it. Setting PluginDirectory before the first launch skips SwiftBar's
# "choose a plugin folder" prompt; a running SwiftBar only reads it at launch,
# so it is restarted. Login starts come from Library/LaunchAgents/local.swiftbar.plist.
set -eu

[ -d /Applications/SwiftBar.app ] || exit 0

defaults write com.ameba.SwiftBar PluginDirectory -string "$HOME/.config/swiftbar"

if pgrep -xq SwiftBar; then
    osascript -e 'quit app "SwiftBar"' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5; do pgrep -xq SwiftBar || break; sleep 1; done
fi
open -g -a SwiftBar
