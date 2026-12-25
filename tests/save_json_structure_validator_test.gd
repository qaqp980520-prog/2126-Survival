extends SceneTree

const Validator = preload("res://tests/support/save_json_structure_validator.gd")

func _initialize() -> void:
	var nested_result: Dictionary = Validator.validate("{\"a\":1,\"b\":[true,false,null,\"x\",-0.25e+2]}")
	_expect_ok("{\"a\":1,\"b\":[true,false,null,\"x\",-0.25e+2]}", "nested JSON with all value types")
	_expect(nested_result.get("number_lexemes", []) == ["1", "-0.25e+2"], "numeric lexemes are preserved by structural validation")
	_expect_ok("  { \"a\": {}, \"b\": [] }  ", "empty nested containers and whitespace")
	_expect_ok("[0,-0,1,-1,1.0,0.0,1e2,-0.25e+2,1E-2]", "valid JSON number forms")
	_expect_ok("{\"a\":1,\"\\u0062\":2}", "escaped distinct object key")
	_expect_ok("\"standalone string\"", "root string value")

	_expect_error("{\"a\":1,\"a\":2}", "duplicate_object_key", "duplicate object key")
	_expect_error("{\"a\":1,\"\\u0061\":2}", "duplicate_object_key", "duplicate decoded key")
	_expect_error("{\"a\" 1}", "expected_colon", "missing object colon")
	_expect_error("[1,]", "trailing_comma", "array trailing comma")
	_expect_error("{\"a\":1,}", "trailing_comma", "object trailing comma")
	_expect_error("[1 2]", "expected_array_separator", "missing array separator")
	_expect_error("{\"a\":1} false", "trailing_content", "trailing root content")
	_expect_error("[1}", "expected_array_separator", "mismatched container close")
	_expect_error("{\"a\":truth}", "invalid_literal", "invalid literal spelling")
	_expect_error("01", "malformed_number", "leading zero")
	_expect_error("-01", "malformed_number", "negative leading zero")
	_expect_error("1.", "malformed_number", "missing fraction digits")
	_expect_error("1e", "malformed_number", "missing exponent digits")
	_expect_error("1e+", "malformed_number", "incomplete positive exponent")
	_expect_error("1e-", "malformed_number", "incomplete negative exponent")
	_expect_error("+1", "unexpected_character", "leading plus sign")
	_expect_error("\"bad\\q\"", "invalid_string_escape", "invalid string escape")

	var max_depth := "[".repeat(Validator.MAX_DEPTH) + "0" + "]".repeat(Validator.MAX_DEPTH)
	_expect_ok(max_depth, "maximum nesting depth is accepted")
	var deep := "[".repeat(Validator.MAX_DEPTH + 1) + "0" + "]".repeat(Validator.MAX_DEPTH + 1)
	_expect_error(deep, "max_depth_exceeded", "nesting depth limit")
	var huge := " ".repeat(Validator.MAX_SOURCE_BYTES + 1)
	_expect_error(huge, "source_too_large", "input byte limit")
	var multibyte_over := "\"" + "é".repeat(int(Validator.MAX_SOURCE_BYTES / 2)) + "\""
	_expect_error(multibyte_over, "source_too_large", "UTF-8 byte limit counts multibyte text")

	quit(0 if failures.is_empty() else 1)

var failures: Array[String] = []

func _expect(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures.append(label)
		push_error("FAIL: " + label)

func _expect_ok(source: String, label: String) -> void:
	var result: Dictionary = Validator.validate(source)
	if bool(result.get("ok", false)):
		print("PASS: ", label)
	else:
		failures.append(label + " -> " + str(result))
		push_error("FAIL: " + label + " -> " + str(result))

func _expect_error(source: String, expected: String, label: String) -> void:
	var result: Dictionary = Validator.validate(source)
	if not bool(result.get("ok", true)) and result.get("error") == expected:
		print("PASS: ", label)
	else:
		failures.append(label + " -> " + str(result))
		push_error("FAIL: " + label + " -> " + str(result))
