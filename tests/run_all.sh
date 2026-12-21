#!/bin/bash
# Full regression: every test, one line per result. Windowed tests open a game window and move the real mouse.
# HEADLESS_ONLY=1 bash tests/run_all.sh <dir>   runs only the tests that are safe while someone is playing.
GODOT="/c/Users/crewd/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.8-stable_win64_console.exe"
OUT="${1:-/tmp}"
cd "$(dirname "$0")/.."
"$GODOT" --headless --path . --import > /dev/null 2>&1
run() { # name, extra-args...
  local name=$1; shift
  if [ -n "$HEADLESS_ONLY" ] && [[ " $* " != *" --headless "* ]]; then echo "$name: skipped (windowed)"; return; fi
  local log="$OUT/rt_$name.txt"
  timeout 600 "$GODOT" "$@" > "$log" 2>&1
  local code=$?
  local errs=$(grep -c "SCRIPT ERROR" "$log")
  local fails=$(grep -c "^FAIL " "$log")
  local res=$(grep -E "^RESULT|parse_all|== END" "$log" | tail -1)
  echo "$name: exit=$code script_errors=$errs fails=$fails  $res"
}
run parse_all --headless --path . --script res://tests/parse_all.gd
run sfx --headless --path . --script res://tests/sfx_test.gd -- "$OUT"
run sim30 --headless --path . --script res://tests/sim_test.gd -- 30 4242
run sim_chaos --headless --path . --script res://tests/sim_test.gd -- 25 77 chaos
run input --path . --script res://tests/input_test.gd -- "$OUT"
run doors --path . --script res://tests/doors_test.gd -- "$OUT"
run combat --path . --script res://tests/combat_test.gd -- "$OUT"
run walk_integration --path . --script res://tests/walk_integration_test.gd -- "$OUT"
run riot --path . --script res://tests/riot_test.gd -- "$OUT"
run playthrough --path . --script res://tests/playthrough_test.gd -- "$OUT"
run perf3d --path . --script res://tests/perf3d.gd -- 50
run model_test --path . --script res://tests/model_test.gd -- "$OUT"
run build_guide --path . --script res://tests/build_guide_shot.gd -- "$OUT"
run funding --headless --path . --script res://tests/funding_test.gd
run regime --headless --path . --script res://tests/regime_test.gd
run policy --headless --path . --script res://tests/policy_test.gd
run logistics --headless --path . --script res://tests/logistics_test.gd
run programs --headless --path . --script res://tests/programs_test.gd
run security --headless --path . --script res://tests/security_test.gd
run events --headless --path . --script res://tests/events_test.gd
run growth --headless --path . --script res://tests/growth_test.gd
run emotion --headless --path . --script res://tests/emotion_test.gd
run walk_smoke --headless --path . --script res://tests/walk_test.gd -- headless
