#!/bin/bash
# Run a windowed test script OFF-SCREEN and without taking keyboard focus (safe while someone is playing).
# usage: bash tests/shot.sh res://tests/<script>.gd <outdir> [extra args]
GODOT="/c/Users/crewd/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.8-stable_win64_console.exe"
cd "$(dirname "$0")/.."
printf '[display]\n\nwindow/size/no_focus=true\n' > override.cfg
trap 'rm -f override.cfg' EXIT
SCRIPT=$1; shift
timeout 300 "$GODOT" --path . --position -6000,-6000 --script "$SCRIPT" -- "$@"
