class_name SquadData
extends Resource
## One fictional squad. Stats 60-98: Timing / Power / PaceSpin / Control.
## Timing scales the batting sweet spot, Power exit velocity,
## PaceSpin delivery pace+turn, Control the bowling accuracy-ring speed.

@export var team_name: String = ""
@export var short_name: String = ""
@export var ovr: int = 80
@export var primary: Color = Color.BLUE
@export var secondary: Color = Color.WHITE
@export var player_names: PackedStringArray = []
@export var timing: PackedInt32Array = []
@export var power: PackedInt32Array = []
@export var pace_spin: PackedInt32Array = []
@export var control: PackedInt32Array = []

func player_count() -> int:
	return player_names.size()

func stat(arr: PackedInt32Array, idx: int) -> int:
	if arr.is_empty():
		return 70
	return clampi(arr[clampi(idx, 0, arr.size() - 1)], 60, 98)

func avg(arr: PackedInt32Array) -> float:
	if arr.is_empty():
		return 70.0
	var s := 0
	for v in arr:
		s += v
	return float(s) / float(arr.size())

## Sweet-spot half-window in seconds for a batsman (Timing + upgrades/bat).
func sweet_spot(idx: int, bonus: int = 0) -> float:
	return 0.045 + float(clampi(stat(timing, idx) + bonus, 60, 99) - 60) * 0.0016

## Accuracy ring shrink seconds (higher Control = slower, easier ring).
func ring_seconds(idx: int, bonus: int = 0) -> float:
	return 0.85 + float(clampi(stat(control, idx) + bonus, 60, 99) - 60) * 0.02
