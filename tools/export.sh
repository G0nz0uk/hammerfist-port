#!/bin/sh
# Builds Hammerfist v2 for Windows (.exe) and Linux / Steam Deck (.x86_64) into build/.
# Needs Godot 4.7.2's export templates (Editor > Manage Export Templates).
# Run from Git Bash: sh tools/export.sh
G="${GODOT:-/c/Users/andre/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe}"
cd "$(dirname "$0")/.." && mkdir -p build || exit 1
"$G" --headless --path game --export-release "Windows Desktop" "../build/Hammerfist-v2.exe" &&
"$G" --headless --path game --export-release "Linux" "../build/Hammerfist-v2.x86_64" &&
ls -l build
