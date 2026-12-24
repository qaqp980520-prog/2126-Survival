extends SceneTree

const NumberLexer = preload("res://tests/support/save_json_number_lexer.gd")

func _initialize() -> void:
	var sample := "{\\"label\\":\\"text 123 and \\\\"quoted\\\\"\\",\\"position\\":[0.9555555582046509,-1.25e+3,0],\\"valid\\":true}"
	var result: Dictionary = NumberLexer.extract_number_lexemes(sample)
	_expect(bool(result.get("ok", false)), "valid JSON lexical forms scan")
	_expect(result.get("tokens", []) == ["0.9555555582046509", "-1.25e+3", "0"], "numeric lexemes retain exact source spelling and string digits are ignored")

	var malformed := NumberLexer.extract_number_lexemes("{\\"n\\":01}")
	_expect(not bool(malformed.get("ok", true)) and malformed.get("error") == "malformed_number", "leading-zero number is rejected")

	var incomplete_exponent := NumberLexer.extract_number_lexemes("{\\"n\\":1e+}")
	_expect(not bool(incomplete_exponent.get("ok", true)), "incomplete exponent is rejected")

	var bad_delimiter := NumberLexer.extract_number_lexemes("{\\"n\\":1x}")
	_expect(not bool(bad_delimiter.get("ok", true)), "invalid number delimiter is rejected")

	var unterminated := NumberLexer.extract_number_lexemes("{\\"s\\":\\"unterminated}")
	_expect(not bool(unterminated.get("ok", true)), "unterminated string is rejected")

	var bad_escape := NumberLexer.extract_number_lexemes("{\\"s\\":\\"bad\\\\q\\"}")
	_expect(not bool(bad_escape.get("ok", true)) and bad_escape.get("error") == "invalid_string_escape", "invalid string escape is rejected")

	var bad_unicode := NumberLexer.extract_number_lexemes("{\\"s\\":\\"\\\\u12G4\\"}")
	_expect(not bool(bad_unicode.get("ok", true)) and bad_unicode.get("error") == "invalid_unicode_escape", "invalid unicode escape is rejected")

	var bad_literal := NumberLexer.extract_number_lexemes("{\\"ok\\":truex}")
	_expect(not bool(bad_literal.get("ok", true)) and bad_literal.get("error") == "invalid_literal_delimiter", "literal suffix is rejected")

	var unknown_literal := NumberLexer.extract_number_lexemes("{\\"ok\\":truth}")
	_expect(not bool(unknown_literal.get("ok", true)), "unknown literal is rejected")

	var oversized := "x".repeat(NumberLexer.MAX_SOURCE_BYTES + 1)
	var oversized_result := NumberLexer.extract_number_lexemes(oversized)
	_expect(not bool(oversized_result.get("ok", true)) and oversized_result.get("error") == "source_too_large", "oversized source is rejected before scanning")

	quit(0 if failures.is_empty() else 1)

var failures: Array[String] = []

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures.append(message)
		push_error("FAIL: " + message)
