extends SceneTree

const NumberLexer = preload("res://tests/support/save_json_number_lexer.gd")

func _initialize() -> void:
	var sample := "{\"label\":\"text 123 and \\\"quoted\\\"\",\"position\":[0.9555555582046509,-1.25e+3,0],\"valid\":true}"
	var result: Dictionary = NumberLexer.extract_number_lexemes(sample)
	print("LEXER_RESULT: ", result)
	_expect(bool(result.get("ok", false)), "valid JSON lexical forms scan")
	_expect(result.get("tokens", []) == ["0.9555555582046509", "-1.25e+3", "0"], "numeric lexemes retain exact source spelling and string digits are ignored")

	var malformed := "{\"n\":01}"
	_expect(not bool(NumberLexer.extract_number_lexemes(malformed).get("ok", true)), "leading-zero number is rejected")

	var incomplete_exponent := "{\"n\":1e+}"
	_expect(not bool(NumberLexer.extract_number_lexemes(incomplete_exponent).get("ok", true)), "incomplete exponent is rejected")

	var bad_delimiter := "{\"n\":1x}"
	_expect(not bool(NumberLexer.extract_number_lexemes(bad_delimiter).get("ok", true)), "invalid number delimiter is rejected")

	var unterminated := "{\"s\":\"unterminated}"
	_expect(not bool(NumberLexer.extract_number_lexemes(unterminated).get("ok", true)), "unterminated string is rejected")

	var bad_escape := "{\"s\":\"bad\\q\"}"
	var bad_escape_result: Dictionary = NumberLexer.extract_number_lexemes(bad_escape)
	_expect(not bool(bad_escape_result.get("ok", true)) and bad_escape_result.get("error") == "invalid_string_escape", "invalid string escape is rejected")

	var bad_unicode := "{\"s\":\"\\u12G4\"}"
	var bad_unicode_result: Dictionary = NumberLexer.extract_number_lexemes(bad_unicode)
	_expect(not bool(bad_unicode_result.get("ok", true)) and bad_unicode_result.get("error") == "invalid_unicode_escape", "invalid unicode escape is rejected")

	var bad_literal := "{\"ok\":truex}"
	var bad_literal_result: Dictionary = NumberLexer.extract_number_lexemes(bad_literal)
	_expect(not bool(bad_literal_result.get("ok", true)) and bad_literal_result.get("error") == "invalid_literal_delimiter", "literal suffix is rejected")

	var unknown_literal := "{\"ok\":truth}"
	_expect(not bool(NumberLexer.extract_number_lexemes(unknown_literal).get("ok", true)), "unknown literal is rejected")

	var oversized := "x".repeat(NumberLexer.MAX_SOURCE_BYTES + 1)
	var oversized_result: Dictionary = NumberLexer.extract_number_lexemes(oversized)
	_expect(not bool(oversized_result.get("ok", true)) and oversized_result.get("error") == "source_too_large", "oversized source is rejected before scanning")

	quit(0 if failures.is_empty() else 1)

var failures: Array[String] = []

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures.append(message)
		push_error("FAIL: " + message)
