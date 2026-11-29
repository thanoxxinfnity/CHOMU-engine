extends RefCounted
class_name ChomuSubtitleTimingSynchronizationParser
## Rendering-independent subtitle timeline, using integer milliseconds and [start, end) cues.
## Cues are Dictionaries: {"start_ms": int, "end_ms": int, "text": String,
## "id": String (optional)}. Input order breaks equal-start ties; overlaps are supported.
## Persistent storage uses packed integer/string arrays, with no per-frame clock or Node.
## Queries binary-search starts and prefix end maxima, then inspect the overlap span.
## Text (including Unicode and markup) is returned verbatim for the caller to display.

const STATE_VERSION: int = 1
const MAX_CUES: int = 100000
const MAX_SOURCE_LENGTH: int = 8388608
const MAX_TIME_MS: int = 3600000000000

var _starts: PackedInt64Array = PackedInt64Array()
var _ends: PackedInt64Array = PackedInt64Array()
var _prefix_ends: PackedInt64Array = PackedInt64Array()
var _texts: PackedStringArray = PackedStringArray()
var _ids: PackedStringArray = PackedStringArray()
var _offset_ms: int = 0
var _audio_time_ms: int = -1
var _active: PackedInt32Array = PackedInt32Array()


## Parse SRT or WebVTT ("srt", "vtt", "webvtt", or "auto"). Returns
## {ok: bool, cue_count: int, error: String}. Failure leaves the entire state intact.
## Accepts BOM/CRLF, multiline text, optional IDs and VTT cue settings. VTT header
## metadata and NOTE/STYLE/REGION blocks are skipped; settings are not rendered.
## Success replaces cues, retains the offset and resets synchronization to -1.
func parse(source: String, format: String = "auto") -> Dictionary:
	if source.length() > MAX_SOURCE_LENGTH:
		return _failure("subtitle source exceeds the length limit")
	var normalized: String = source.trim_prefix("\ufeff").replace("\r\n", "\n").replace("\r", "\n")
	var selected: String = format.to_lower()
	var lines: PackedStringArray = normalized.split("\n")
	var has_header: bool = not lines.is_empty() and _is_vtt_header(lines[0])
	if selected == "auto":
		selected = "vtt" if has_header else "srt"
	if selected == "webvtt":
		selected = "vtt"
	if selected != "srt" and selected != "vtt":
		return _failure("unsupported subtitle format")
	if selected == "vtt" and not has_header:
		return _failure("WebVTT requires a WEBVTT header")
	var parsed: Array = []
	var block: PackedStringArray = PackedStringArray()
	var in_header: bool = selected == "vtt"
	for line_index in range(lines.size() + 1):
		var line: String = lines[line_index] if line_index < lines.size() else ""
		if in_header:
			if line_index > 0 and line.strip_edges().is_empty():
				in_header = false
			elif line_index > 0 and line.contains("-->"):
				return _failure("WebVTT header must end with a blank line")
			continue
		if not line.strip_edges().is_empty():
			block.append(line)
			continue
		if block.is_empty():
			continue
		var cue_result: Dictionary = _parse_block(block, selected, parsed.size())
		block = PackedStringArray()
		if not cue_result["ok"]:
			return _failure(str(cue_result["error"]))
		if cue_result.has("cue"):
			parsed.append(cue_result["cue"])
			if parsed.size() > MAX_CUES:
				return _failure("too many subtitle cues")
	return set_cues(parsed)


## Install dialogue/display arrays through the same validated cue layout as parsing.
## Times must be integers with 0 <= start_ms < end_ms <= MAX_TIME_MS.
## Returns the parse result layout; failure is atomic. Empty input clears the timeline.
func set_cues(cues: Array) -> Dictionary:
	var prepared: Dictionary = _prepare_cues(cues)
	if not prepared["ok"]:
		return _failure(str(prepared["error"]))
	_install(prepared)
	return {"ok": true, "cue_count": _starts.size(), "error": ""}


## Number of installed cues; no cue Dictionaries are allocated by this call.
func get_cue_count() -> int:
	return _starts.size()


## Return independent cue Dictionaries in stable start-time order.
func get_cues() -> Array:
	var output: Array = []
	for cue_index in range(_starts.size()):
		output.append(_cue_at(cue_index))
	return output


## Positive offset delays display: subtitle_time = audio_time - offset.
## Offset is clamped to +/- MAX_TIME_MS. The next synchronize reports transitions.
func set_offset_ms(offset_ms: int) -> void:
	_offset_ms = clampi(offset_ms, -MAX_TIME_MS, MAX_TIME_MS)


## Current presentation offset, in integer milliseconds.
func get_offset_ms() -> int:
	return _offset_ms


## Pure, seek-safe query. Returns all active cues in timeline order. Negative or
## out-of-bounds audio times return []. Does not change synchronization state.
func get_active_cues(audio_time_ms: int) -> Array:
	return _cues_at_indices(_find_active_indices(audio_time_ms))


## Synchronize to an externally supplied audio playhead (no accumulated delta).
## Returns {audio_time_ms, active, entered, exited}, with arrays of cue Dictionaries.
## Supports backward seeks and overlaps. Negative input clears active cues; other
## times clamp to MAX_TIME_MS. Repeating a time produces no duplicate transitions.
func synchronize(audio_time_ms: int) -> Dictionary:
	_audio_time_ms = clampi(audio_time_ms, -1, MAX_TIME_MS)
	var next_active: PackedInt32Array = _find_active_indices(_audio_time_ms)
	var entered: Array = []
	var exited: Array = []
	var old_index: int = 0
	var next_index: int = 0
	while old_index < _active.size() or next_index < next_active.size():
		if old_index >= _active.size():
			entered.append(_cue_at(next_active[next_index]))
			next_index += 1
		elif next_index >= next_active.size():
			exited.append(_cue_at(_active[old_index]))
			old_index += 1
		elif _active[old_index] == next_active[next_index]:
			old_index += 1
			next_index += 1
		elif _active[old_index] < next_active[next_index]:
			exited.append(_cue_at(_active[old_index]))
			old_index += 1
		else:
			entered.append(_cue_at(next_active[next_index]))
			next_index += 1
	_active = next_active
	return {"audio_time_ms": _audio_time_ms, "active": _cues_at_indices(_active), "entered": entered, "exited": exited}


## Detached, versioned save data composed only of Dictionaries, Arrays and scalars.
func save_state() -> Dictionary:
	return {"version": STATE_VERSION, "cues": get_cues(), "offset_ms": _offset_ms, "audio_time_ms": _audio_time_ms}


## Atomically restore save_state() data, rebuilding indexes and active membership.
## Integer-valued floats are accepted for saved times/version after JSON round trips.
## Returns false for malformed/unknown-version data; no signals or transitions fire.
func load_state(state: Dictionary) -> bool:
	if not _is_saved_integer(state.get("version"), STATE_VERSION, STATE_VERSION):
		return false
	if not _is_saved_integer(state.get("offset_ms"), -MAX_TIME_MS, MAX_TIME_MS):
		return false
	if not _is_saved_integer(state.get("audio_time_ms"), -1, MAX_TIME_MS):
		return false
	if not state.get("cues") is Array:
		return false
	var restored_cues: Array = []
	var saved_cues: Array = state["cues"]
	if saved_cues.size() > MAX_CUES:
		return false
	for entry in saved_cues:
		if not entry is Dictionary:
			return false
		var cue: Dictionary = entry.duplicate()
		if not _is_saved_integer(cue.get("start_ms"), 0, MAX_TIME_MS):
			return false
		if not _is_saved_integer(cue.get("end_ms"), 0, MAX_TIME_MS):
			return false
		cue["start_ms"] = int(cue["start_ms"])
		cue["end_ms"] = int(cue["end_ms"])
		restored_cues.append(cue)
	var prepared: Dictionary = _prepare_cues(restored_cues)
	if not prepared["ok"]:
		return false
	_install(prepared)
	_offset_ms = int(state["offset_ms"])
	_audio_time_ms = int(state["audio_time_ms"])
	_active = _find_active_indices(_audio_time_ms)
	return true


func _failure(message: String) -> Dictionary:
	return {"ok": false, "cue_count": _starts.size(), "error": message}


func _is_vtt_header(line: String) -> bool:
	return line == "WEBVTT" or line.begins_with("WEBVTT ") or line.begins_with("WEBVTT\t")


func _parse_block(block: PackedStringArray, format: String, ordinal: int) -> Dictionary:
	var first: String = block[0]
	if format == "vtt":
		if first == "NOTE" or first.begins_with("NOTE ") or first.begins_with("NOTE\t") or first == "STYLE" or first == "REGION":
			return {"ok": true}
	var timing_index: int = 0 if first.contains("-->") else 1
	if timing_index >= block.size() - 1:
		return {"ok": false, "error": "cue needs a timing line and display text"}
	var halves: PackedStringArray = block[timing_index].split("-->")
	if halves.size() != 2:
		return {"ok": false, "error": "cue needs exactly one timing separator"}
	var finish_tokens: PackedStringArray = halves[1].strip_edges().replace("\t", " ").split(" ", false)
	if finish_tokens.is_empty() or (format == "srt" and finish_tokens.size() != 1):
		return {"ok": false, "error": "invalid cue end timestamp"}
	var start_ms: int = _parse_timestamp(halves[0].strip_edges(), format)
	var end_ms: int = _parse_timestamp(finish_tokens[0], format)
	if start_ms < 0 or end_ms <= start_ms:
		return {"ok": false, "error": "cue timestamps must form a positive duration"}
	var text_lines: PackedStringArray = PackedStringArray()
	for line_index in range(timing_index + 1, block.size()):
		text_lines.append(block[line_index])
	var cue_id: String = first if timing_index == 1 else str(ordinal + 1)
	return {"ok": true, "cue": {"id": cue_id, "start_ms": start_ms, "end_ms": end_ms, "text": "\n".join(text_lines)}}


func _parse_timestamp(token: String, format: String) -> int:
	var separator: String = "," if format == "srt" else "."
	var fraction: PackedStringArray = token.split(separator)
	if fraction.size() != 2 or not _is_digits(fraction[1], 3, 3):
		return -1
	var clock_parts: PackedStringArray = fraction[0].split(":")
	if clock_parts.size() != 3 and not (format == "vtt" and clock_parts.size() == 2):
		return -1
	var hours: int = 0
	var minute_index: int = clock_parts.size() - 2
	if clock_parts.size() == 3:
		if not _is_digits(clock_parts[0], 2, 6):
			return -1
		hours = int(clock_parts[0])
	if not _is_digits(clock_parts[minute_index], 2, 2) or not _is_digits(clock_parts[minute_index + 1], 2, 2):
		return -1
	var minutes: int = int(clock_parts[minute_index])
	var seconds: int = int(clock_parts[minute_index + 1])
	if minutes >= 60 or seconds >= 60:
		return -1
	return ((hours * 60 + minutes) * 60 + seconds) * 1000 + int(fraction[1])


func _is_digits(token: String, minimum: int, maximum: int) -> bool:
	if token.length() < minimum or token.length() > maximum:
		return false
	for character_index in range(token.length()):
		var code: int = token.unicode_at(character_index)
		if code < 48 or code > 57:
			return false
	return true


func _is_saved_integer(value: Variant, minimum: int, maximum: int) -> bool:
	if typeof(value) == TYPE_INT:
		return value >= minimum and value <= maximum
	if typeof(value) == TYPE_FLOAT:
		var number: float = value
		return is_finite(number) and number >= minimum and number <= maximum and floor(number) == number
	return false


func _prepare_cues(cues: Array) -> Dictionary:
	if cues.size() > MAX_CUES:
		return {"ok": false, "error": "too many subtitle cues"}
	var ordered: Array = []
	for cue_index in range(cues.size()):
		if not cues[cue_index] is Dictionary:
			return {"ok": false, "error": "each cue must be a Dictionary"}
		var cue: Dictionary = cues[cue_index]
		if typeof(cue.get("start_ms")) != TYPE_INT or typeof(cue.get("end_ms")) != TYPE_INT:
			return {"ok": false, "error": "cue times must be integer milliseconds"}
		var start_ms: int = cue["start_ms"]
		var end_ms: int = cue["end_ms"]
		if start_ms < 0 or end_ms <= start_ms or end_ms > MAX_TIME_MS:
			return {"ok": false, "error": "cue timestamps are outside valid bounds"}
		if typeof(cue.get("text")) != TYPE_STRING or typeof(cue.get("id", "")) != TYPE_STRING:
			return {"ok": false, "error": "cue text and id must be Strings"}
		ordered.append({"start_ms": start_ms, "end_ms": end_ms, "text": cue["text"], "id": cue.get("id", str(cue_index + 1)), "ordinal": cue_index})
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["start_ms"] == b["start_ms"]:
			return a["ordinal"] < b["ordinal"]
		return a["start_ms"] < b["start_ms"]
	)
	var starts: PackedInt64Array = PackedInt64Array()
	var ends: PackedInt64Array = PackedInt64Array()
	var prefix: PackedInt64Array = PackedInt64Array()
	var texts: PackedStringArray = PackedStringArray()
	var ids: PackedStringArray = PackedStringArray()
	starts.resize(ordered.size())
	ends.resize(ordered.size())
	prefix.resize(ordered.size())
	texts.resize(ordered.size())
	ids.resize(ordered.size())
	var maximum_end: int = 0
	for cue_index in range(ordered.size()):
		var cue: Dictionary = ordered[cue_index]
		starts[cue_index] = cue["start_ms"]
		ends[cue_index] = cue["end_ms"]
		maximum_end = maxi(maximum_end, ends[cue_index])
		prefix[cue_index] = maximum_end
		texts[cue_index] = cue["text"]
		ids[cue_index] = cue["id"]
	return {"ok": true, "starts": starts, "ends": ends, "prefix": prefix, "texts": texts, "ids": ids}


func _install(prepared: Dictionary) -> void:
	_starts = prepared["starts"]
	_ends = prepared["ends"]
	_prefix_ends = prepared["prefix"]
	_texts = prepared["texts"]
	_ids = prepared["ids"]
	_audio_time_ms = -1
	_active = PackedInt32Array()


func _cue_at(cue_index: int) -> Dictionary:
	return {"start_ms": _starts[cue_index], "end_ms": _ends[cue_index], "text": _texts[cue_index], "id": _ids[cue_index]}


func _cues_at_indices(indices: PackedInt32Array) -> Array:
	var output: Array = []
	for cue_index in indices:
		output.append(_cue_at(cue_index))
	return output


func _find_active_indices(audio_time_ms: int) -> PackedInt32Array:
	var output: PackedInt32Array = PackedInt32Array()
	if audio_time_ms < 0 or audio_time_ms > MAX_TIME_MS:
		return output
	var subtitle_time: int = audio_time_ms - _offset_ms
	var low: int = 0
	var high: int = _starts.size()
	while low < high:
		var middle: int = low + ((high - low) >> 1)
		if _starts[middle] <= subtitle_time:
			low = middle + 1
		else:
			high = middle
	var upper: int = low
	low = 0
	high = upper
	while low < high:
		var middle: int = low + ((high - low) >> 1)
		if _prefix_ends[middle] <= subtitle_time:
			low = middle + 1
		else:
			high = middle
	for cue_index in range(low, upper):
		if _ends[cue_index] > subtitle_time:
			output.append(cue_index)
	return output
