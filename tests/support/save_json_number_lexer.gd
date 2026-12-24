extends RefCounted
## Test-only JSON numeric-lexeme scanner.
## It preserves source spellings; it is not a JSON parser or canonicalizer.

static func extract_number_lexemes(source: String) -> Dictionary:
	var tokens: Array[String] = []
	var i := 0
	var length := source.length()
	var number_pattern := RegEx.new()
	var compile_error := number_pattern.compile("^-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?$")
	if compile_error != OK:
		return {"ok": false, "error": "number_regex_compile"}

	while i < length:
		var ch := source.substr(i, 1)
		if ch == "\"" :
			i += 1
			var closed := false
			var escaped := false
			while i < length:
				var string_ch := source.substr(i, 1)
				if escaped:
					escaped = false
				elif string_ch == "\\":
					escaped = true
				elif string_ch == "\"" :
					closed = true
					i += 1
					break
				i += 1
			if not closed or escaped:
				return {"ok": false, "error": "unterminated_string"}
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
			if i < length:
				var delimiter := source.substr(i, 1)
				if delimiter not in [",", "]", "}", " ", "\t", "\r", "\n"]:
					return {"ok": false, "error": "invalid_number_delimiter", "offset": i}
			tokens.append(lexeme)
			continue

		if ch in ["{", "}", "[", "]", ":", ",", " ", "\t", "\r", "\n"] or ch in ["t", "r", "u", "e", "f", "a", "l", "s", "n"]:
			i += 1
			continue
		return {"ok": false, "error": "unexpected_character", "offset": i}

	return {"ok": true, "tokens": tokens}
