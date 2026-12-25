extends SceneTree

const Validator = preload("res://tests/support/save_json_structure_validator.gd")
const FIXTURE_PATH := "res://tests/fixtures/save_v1_surfaceworld_godot43_captured.json"
const EXPECTED_LENGTH := 20314
const EXPECTED_SHA256 := "83bec10fcc4970baf23f8193464bd3c9c7ff7e8b1c831dcbedcf1802e64216ae"
const EXPECTED_SPATIAL_TOKEN := "0.955555558204651"

var failures: Array[String] = []

func _initialize() -> void:
	var file := FileAccess.open(FIXTURE_PATH, FileAccess.READ)
	_expect(file != null, "captured Godot 4.3 v1 fixture opens")
	if file == null:
		quit(1)
		return

	var source := file.get_as_text()
	file.close()

	_expect(source.length() == EXPECTED_LENGTH, "captured fixture retains exact character length")
	_expect(source.sha256_text() == EXPECTED_SHA256, "captured fixture retains recorded SHA-256")

	var result: Dictionary = Validator.validate(source)
	_expect(bool(result.get("ok", false)), "strict JSON validator accepts captured v1 payload")
	var lexemes: Array = result.get("number_lexemes", [])
	_expect(not lexemes.is_empty(), "captured v1 payload yields numeric lexemes")
	_expect(lexemes.has(EXPECTED_SPATIAL_TOKEN), "captured spatial number lexeme remains exact")

	quit(0 if failures.is_empty() else 1)

func _expect(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures.append(label)
		push_error("FAIL: " + label)
