extends RefCounted
## Test-only JSON numeric-lexeme scanner.
## It validates lexical forms and preserves number spelling; it is not a JSON parser or canonicalizer.

const MAX_SOURCE_BYTES := 1048576

static func extract_number_lexemes(source: String) -> Dictionary:
	if source.to_utf8_buffer().size() > MAX_SOURCE_BYTES:
		return {"ok": false, "error": "source_too_large"}

	var tokens: Array[String] = []
	var i := 0
	var length := source.length()
	var number_pattern := RegEx.new()
	var compile_error := number_pattern.compile("^-?(0|[1-9][0-9]*)(\\\\.[0-9]+)?([eE][+-]?[0-9]+)?$")
	if compile_error != OK:
		return {"ok": false, "error": "number_regex_compile"}

	while i < length:
		var ch := source.substr(i, 1)
		if ch == "\\"":
			var string_result := _scan_string(source, i)
			if not bool(string_result.get("ok", false)):
				return string_result
			i = int(string_result.get("end", i))
			continue

		if ch == "-" or (ch >= "0" and ch <= "9"):
			var start := i
			while i < length:
				var number_ch := source.substr(i, 1)
				if (number_ch >= "0" and number_ch <= "9") or number_ch in [".", "e", "E", "+", "-"]:
					i += 1
				else:
					break
			var lexeme := source.substr(start, i - start)
			if number_pattern.search(lexeme) == null:
				return {"ok": false, "error": "malformed_number", "offset": start, "token": lexeme}
			if i < length and not _is_delimiter(source.substr(i, 1)):
				return {"ok": false, "error": "invalid_number_delimiter", "offset": i}
			tokens.append(lexeme)
			continue

		if ch in ["t", "f", "n"]:
			var literal := "true" if ch == "t" else ("false" if ch == "f" else "null")
			if source.substr(i, literal.length()) != literal:
				return {"ok": false, "error": "invalid_literal", "offset": i}
			i += literal.length()
			if i < length and not _is_delimiter(source.substr(i, 1)):
				return {"ok": false, "error": "invalid_literal_delimiter", "offset": i}
			continue

		if ch in ["{", "}", "[", "]", ":", ",", " ", "\\t", "\\r", "\\n"]:
			i += 1
			continue
		return {"ok": false, "error": "unexpected_character", "offset": i}

	return {"ok": true, "tokens": tokens}


static func _scan_string(source: String, start: int) -> Dictionary:
	var i := start + 1
	while i < source.length():
		var ch := source.substr(i, 1)
		if ch == "\\""":
			return {"ok": true, "end": i + 1}
		if ch.unicode_at(0) < 0x20:
			return {"ok": false, "error": "unescaped_control_character", "offset": i}
		if ch == "\\\\":
			i += 1
			if i >= source.length():
				return {"ok": false, "error": "unterminated_string", "offset": start}
			var escaped := source.substr(i, 1)
			if escaped in ["\\\"", "\\\\", "/", "b", "f", "n", "r", "t"]:
				i += 1
				continue
			if escaped == "u":
				if i + 4 >= source.length():
					return {"ok": false, "error": "invalid_unicode_escape", "offset": i - 1}
				for digit_index in range(i + 1, i + 5):
					if not _is_hex_digit(source.substr(digit_index, 1)):
						return {"ok": false, "error": "invalid_unicode_escape", "offset": digit_index}
				i += 5
				continue
			return {"ok": false, "error": "invalid_string_escape", "offset": i}
		i += 1
	return {"ok": false, "error": "unterminated_string", "offset": start}


static func _is_hex_digit(ch: String) -> bool:
	return (ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")


static func _is_delimiter(ch: String) -> bool:
	return ch in [",", "]", "}", " ", "\\t", "\\r", "\\n"]
