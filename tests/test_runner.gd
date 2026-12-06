class_name TestRunner
extends RefCounted
## Minimal dependency-free assertion harness for headless Godot runs.

var passed: int = 0
var failed: int = 0
var assertions: int = 0
var failures: Array[String] = []
var current_check: String = ""
var notes: Array[String] = []
var _check_failed: bool = false
var _start_msec: int = 0

func begin(check_name: String) -> void:
	if current_check != "":
		finish()
	current_check = check_name
	_check_failed = false
	notes.clear()
	_start_msec = Time.get_ticks_msec()

func note(text: String) -> void:
	notes.append(text)

func expect(condition: bool, detail: String = "") -> bool:
	assertions += 1
	if condition:
		return true
	_check_failed = true
	if failures.size() < 40:
		var line := "    FAIL [%s] %s" % [current_check, detail]
		failures.append(line)
		printerr(line)
	return false

func expect_eq(actual: Variant, expected: Variant, label: String = "") -> bool:
	return expect(actual == expected, "%s expected=%s actual=%s" % [label, str(expected), str(actual)])

func expect_near(actual: float, expected: float, tolerance: float, label: String = "") -> bool:
	return expect(
		absf(actual - expected) <= tolerance,
		"%s expected=%.8f ± %.8f actual=%.8f" % [label, expected, tolerance, actual]
	)

func finish() -> void:
	if current_check == "":
		return
	var elapsed := Time.get_ticks_msec() - _start_msec
	if _check_failed:
		failed += 1
		print("  FAIL  %-34s (%d ms)" % [current_check, elapsed])
	else:
		passed += 1
		var suffix := " · " + "; ".join(notes) if not notes.is_empty() else ""
		print("  PASS  %-34s (%d ms)%s" % [current_check, elapsed, suffix])
	current_check = ""

func print_summary(engine_version: String) -> void:
	finish()
	print("\nEngine: %s | Generator: v%d | Sim: v%d" % [
		engine_version, GameRules.GENERATOR_VERSION, GameRules.SIM_VERSION
	])
	print("Checks: %d passed, %d failed | Assertions: %d" % [passed, failed, assertions])
