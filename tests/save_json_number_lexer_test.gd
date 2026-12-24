extends SceneTree

const NumberLexer = preload("res://tests/support/save_json_number_lexer.gd")

func _initialize() -> void:
	var sample := "{\"label\":\"text 123 and \\\"quoted\\\"\",\"position\":[0.9555555582046509,-1.25e+3,0]}"
	var result: Dictionary = NumberLexer.extract_number_lexemes(sample)
	_expect(bool(result.get("ok", false)), "valid JSON-like input scans")
	_expect(result.get("tokens", []) == ["0.9555555582046509", "-1.25e+3", "0"], "numeric lexemes retain exact source spelling and string digits are ignored")

	var malformed := NumberLexer.extract_number_lexemes("{\"n\":01}")
	_expect(not bool(malformed.get("ok", true)) and malformed.get("error") == "malformed_number", "leading-zero number is rejected")

	var incomplete_exponent := NumberLexer.extract_number_lexemes("{\"n\":1e+}")
	_expect(not bool(incomplete_exponent.get("ok", true)), "incomplete exponent is rejected")

	var bad_delimiter := NumberLexer.extract_number_lexemes("{\"n\":1x}")
	_expect(not bool(bad_delimiter.get("ok", true)), "invalid number delimiter is rejected")

	var unterminated := NumberLexer.extract_number_lexemes("{\"s\":\"unterminated}")
	_expect(not bool(unterminated.get("ok", true)), "unterminated string is rejected")

	quit(0 if failures.is_empty() else 1)

var failures: Array[String] = []

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures.append(message)
		push_error("FAIL: " + message)
