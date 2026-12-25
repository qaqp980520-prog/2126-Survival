extends RefCounted
## Test-only strict JSON structure validator.
## Preserves numeric lexemes and rejects duplicate decoded object keys.

const MAX_SOURCE_BYTES := 1048576
const MAX_DEPTH := 64

static func validate(source: String) -> Dictionary:
	if source.to_utf8_buffer().size() > MAX_SOURCE_BYTES:
		return {"ok": false, "error": "source_too_large", "offset": 0}
	var number_re := RegEx.new()
	if number_re.compile("^-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?") != OK:
		return {"ok": false, "error": "number_regex_compile", "offset": 0}
	var state := {"pos": 0, "numbers": [], "number_re": number_re}
	_skip_ws(source, state)
	var parsed := _parse_value(source, state, 0)
	if not bool(parsed.get("ok", false)):
		return parsed
	_skip_ws(source, state)
	if int(state.pos) != source.length():
		return _error("trailing_content", int(state.pos))
	return {"ok": true, "number_lexemes": state.numbers}


static func _parse_value(source: String, state: Dictionary, depth: int) -> Dictionary:
	_skip_ws(source, state)
	var pos := int(state.pos)
	if pos >= source.length():
		return _error("unexpected_end", pos)
	var ch := source.substr(pos, 1)
	if ch == "{":
		return _parse_object(source, state, depth)
	if ch == "[":
		return _parse_array(source, state, depth)
	if ch == "\"":
		var string_result := _scan_string(source, pos)
		if not bool(string_result.get("ok", false)):
			return string_result
		state.pos = int(string_result.end)
		return {"ok": true}
	if ch == "t":
		return _parse_literal(source, state, "true")
	if ch == "f":
		return _parse_literal(source, state, "false")
	if ch == "n":
		return _parse_literal(source, state, "null")
	if ch == "-" or (ch >= "0" and ch <= "9"):
		var match: RegExMatch = state.number_re.search(source.substr(pos))
		if match == null:
			return _error("malformed_number", pos)
		var token := match.get_string()
		var end := pos + token.length()
		if end < source.length():
			var next_ch := source.substr(end, 1)
			if next_ch in [".", "e", "E"] or ((token == "0" or token == "-0") and next_ch >= "0" and next_ch <= "9"):
				return _error("malformed_number", pos)
			if not _is_value_delimiter(next_ch):
				return _error("invalid_number_delimiter", end)
		state.numbers.append(token)
		state.pos = end
		return {"ok": true}
	return _error("unexpected_character", pos)


static func _parse_object(source: String, state: Dictionary, depth: int) -> Dictionary:
	if depth >= MAX_DEPTH:
		return _error("max_depth_exceeded", int(state.pos))
	state.pos = int(state.pos) + 1
	_skip_ws(source, state)
	if _consume(source, state, "}"):
		return {"ok": true}
	var keys := {}
	while true:
		_skip_ws(source, state)
		var key_start := int(state.pos)
		if key_start >= source.length() or source.substr(key_start, 1) != "\"":
			return _error("object_key_must_be_string", key_start)
		var key_result := _scan_string(source, key_start)
		if not bool(key_result.get("ok", false)):
			return key_result
		var raw_key := source.substr(key_start, int(key_result.end) - key_start)
		var decoded_key_variant: Variant = JSON.parse_string(raw_key)
		if decoded_key_variant == null:
			return _error("invalid_object_key", key_start)
		var decoded_key := String(decoded_key_variant)
		if keys.has(decoded_key):
			return _error("duplicate_object_key", key_start)
		keys[decoded_key] = true
		state.pos = int(key_result.end)
		_skip_ws(source, state)
		if not _consume(source, state, ":"):
			return _error("expected_colon", int(state.pos))
		var value_result := _parse_value(source, state, depth + 1)
		if not bool(value_result.get("ok", false)):
			return value_result
		_skip_ws(source, state)
		if _consume(source, state, "}"):
			return {"ok": true}
		if not _consume(source, state, ","):
			return _error("expected_object_separator", int(state.pos))
		_skip_ws(source, state)
		if int(state.pos) < source.length() and source.substr(int(state.pos), 1) == "}":
			return _error("trailing_comma", int(state.pos))
	return _error("unexpected_end", int(state.pos))


static func _parse_array(source: String, state: Dictionary, depth: int) -> Dictionary:
	if depth >= MAX_DEPTH:
		return _error("max_depth_exceeded", int(state.pos))
	state.pos = int(state.pos) + 1
	_skip_ws(source, state)
	if _consume(source, state, "]"):
		return {"ok": true}
	while true:
		var value_result := _parse_value(source, state, depth + 1)
		if not bool(value_result.get("ok", false)):
			return value_result
		_skip_ws(source, state)
		if _consume(source, state, "]"):
			return {"ok": true}
		if not _consume(source, state, ","):
			return _error("expected_array_separator", int(state.pos))
		_skip_ws(source, state)
		if int(state.pos) < source.length() and source.substr(int(state.pos), 1) == "]":
			return _error("trailing_comma", int(state.pos))
	return _error("unexpected_end", int(state.pos))


static func _parse_literal(source: String, state: Dictionary, literal: String) -> Dictionary:
	var pos := int(state.pos)
	if source.substr(pos, literal.length()) != literal:
		return _error("invalid_literal", pos)
	var end := pos + literal.length()
	if end < source.length() and not _is_value_delimiter(source.substr(end, 1)):
		return _error("invalid_literal_delimiter", end)
	state.pos = end
	return {"ok": true}


static func _scan_string(source: String, start: int) -> Dictionary:
	var i := start + 1
	while i < source.length():
		var ch := source.substr(i, 1)
		if ch == "\"":
			return {"ok": true, "end": i + 1}
		if ch.unicode_at(0) < 0x20:
			return _error("unescaped_control_character", i)
		if ch == "\\":
			i += 1
			if i >= source.length():
				return _error("unterminated_string", start)
			var escaped := source.substr(i, 1)
			if escaped in ["\"", "\\", "/", "b", "f", "n", "r", "t"]:
				i += 1
				continue
			if escaped == "u":
				if i + 4 >= source.length():
					return _error("invalid_unicode_escape", i - 1)
				for j in range(i + 1, i + 5):
					if not _is_hex(source.substr(j, 1)):
						return _error("invalid_unicode_escape", j)
				i += 5
				continue
			return _error("invalid_string_escape", i)
		i += 1
	return _error("unterminated_string", start)


static func _skip_ws(source: String, state: Dictionary) -> void:
	while int(state.pos) < source.length() and source.substr(int(state.pos), 1) in [" ", "\t", "\r", "\n"]:
		state.pos = int(state.pos) + 1


static func _consume(source: String, state: Dictionary, expected: String) -> bool:
	if int(state.pos) < source.length() and source.substr(int(state.pos), 1) == expected:
		state.pos = int(state.pos) + 1
		return true
	return false


static func _is_hex(ch: String) -> bool:
	return (ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")


static func _is_value_delimiter(ch: String) -> bool:
	return ch in [",", "]", "}", " ", "\t", "\r", "\n"]


static func _error(code: String, offset: int) -> Dictionary:
	return {"ok": false, "error": code, "offset": offset}
