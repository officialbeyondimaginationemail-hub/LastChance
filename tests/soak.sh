#!/bin/bash
# Runs the headless simulation for several seeds and reports script errors and final state.
GODOT="/c/Users/crewd/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.8-stable_win64_console.exe"
cd "$(dirname "$0")/.."
for seed in 11 222 3333; do
  echo "=== seed $seed"
  "$GODOT" --headless --path . --script res://tests/sim_test.gd -- 45 $seed 2>&1 | grep -E "SCRIPT ERROR|ERROR:|== END|^stats|fight causes|save/load|post-load" | cut -c1-260
done
