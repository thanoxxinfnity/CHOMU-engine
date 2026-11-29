extends RefCounted
class_name ChomuMultiLanguageLocalizationManager
## Isolated, headless localization service; does not change TranslationServer globals.
## Catalog: {"menu.play": "Play", "coins": {"one": "{count} coin", "other": "{count} coins"}}.
## Locale IDs are normalized (hi-IN -> hi_in). Lookup visits the active locale,
## its parents, then the fallback locale and its parents. Missing keys return the key.
## Register only needed catalogs to limit RAM; no rendered text or translation cache is held.

## Emitted after a successful locale change, including registration of the first locale.
signal locale_changed(old_locale: String, new_locale: String)

const PLURAL_RULES: Array[String] = ["one_other", "zero_one_other", "other", "slavic", "arabic"]
const PLURAL_FORMS: Array[String] = ["zero", "one", "two", "few", "many", "other"]
var _catalogs: Dictionary = {}
var _rules: Dictionary = {}
var _locale: String = ""
var _fallback_locale: String = ""

## Adds/replaces a catalog atomically, taking a deep copy. Keys are case-sensitive.
## Entries are strings or plural dictionaries with a required "other" string.
## Rules: one_other (English), zero_one_other (Hindi/French), other (Japanese),
## slavic (Russian/Ukrainian), arabic. Counts passed to text_plural are integers.
func register_locale(locale: String, messages: Dictionary, plural_rule: String = "one_other") -> bool:
	var normalized: String = _normalize(locale)
	if normalized.is_empty() or not PLURAL_RULES.has(plural_rule) or not _valid_messages(messages):
		return false
	_catalogs[normalized] = messages.duplicate(true)
	_rules[normalized] = plural_rule
	if _fallback_locale.is_empty():
		_fallback_locale = normalized
	if _locale.is_empty():
		set_locale(normalized)
	return true

## Selects a registered locale; an unknown locale leaves state unchanged.
func set_locale(locale: String) -> bool:
	var normalized: String = _normalize(locale)
	if not _catalogs.has(normalized):
		return false
	if normalized != _locale:
		var previous: String = _locale
		_locale = normalized
		locale_changed.emit(previous, _locale)
	return true

## Selects the registered fallback used after the active locale's parent chain.
func set_fallback_locale(locale: String) -> bool:
	var normalized: String = _normalize(locale)
	if not _catalogs.has(normalized):
		return false
	_fallback_locale = normalized
	return true

## Returns the selected normalized locale, or "" before any registration.
func get_locale() -> String:
	return _locale

## Returns the normalized fallback locale.
func get_fallback_locale() -> String:
	return _fallback_locale

## Returns a sorted copy of the registered locale IDs.
func get_locales() -> Array[String]:
	var result: Array[String] = []
	for locale: String in _catalogs:
		result.append(locale)
	result.sort()
	return result

## Formats {key} placeholders using String.format; unknown placeholders remain intact.
## A plural entry requested as ordinary text uses its "other" form.
func text(key: String, parameters: Dictionary = {}) -> String:
	for locale: String in _lookup_chain():
		var messages: Dictionary = _catalogs[locale]
		if messages.has(key):
			var entry: Variant = messages[key]
			var template: String = entry if entry is String else entry["other"]
			return template.format(parameters)
	return key

## Resolves the key first, then uses that catalog's rule (including on fallback).
## Negative counts use their magnitude for grammar; {count} preserves the signed value.
## The supplied count overrides a parameters["count"] value.
func text_plural(key: String, count: int, parameters: Dictionary = {}) -> String:
	for locale: String in _lookup_chain():
		var messages: Dictionary = _catalogs[locale]
		if messages.has(key):
			var entry: Variant = messages[key]
			var template: String
			if entry is String:
				template = entry
			else:
				var form: String = _plural_form(count, _rules[locale])
				template = entry.get(form, entry["other"])
			var values: Dictionary = parameters.duplicate()
			values["count"] = count
			return template.format(values)
	return key

## JSON-compatible snapshot, including catalogs, rules and selection. Copies all data.
func save_state() -> Dictionary:
	return {"version": 1, "locale": _locale, "fallback_locale": _fallback_locale,
		"catalogs": _catalogs.duplicate(true), "rules": _rules.duplicate(true)}

## Validates the entire snapshot before committing; failure changes nothing.
## Emits locale_changed once if the restored selection differs.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1:
		return false
	if not state.get("catalogs") is Dictionary or not state.get("rules") is Dictionary:
		return false
	if not state.get("locale") is String or not state.get("fallback_locale") is String:
		return false
	var catalogs: Dictionary = state["catalogs"]
	var rules: Dictionary = state["rules"]
	var selected: String = state["locale"]
	var fallback: String = state["fallback_locale"]
	if catalogs.size() != rules.size():
		return false
	for locale: Variant in catalogs:
		if not locale is String or locale.is_empty() or _normalize(locale) != locale:
			return false
		if not catalogs[locale] is Dictionary or not _valid_messages(catalogs[locale]):
			return false
		if not rules.has(locale) or not rules[locale] is String or not PLURAL_RULES.has(rules[locale]):
			return false
	if catalogs.is_empty():
		if not selected.is_empty() or not fallback.is_empty():
			return false
	elif not catalogs.has(selected) or not catalogs.has(fallback):
		return false
	var previous: String = _locale
	_catalogs = catalogs.duplicate(true)
	_rules = rules.duplicate(true)
	_locale = selected
	_fallback_locale = fallback
	if previous != _locale:
		locale_changed.emit(previous, _locale)
	return true

func _normalize(locale: String) -> String:
	var normalized: String = locale.strip_edges().to_lower().replace("-", "_")
	if normalized.is_empty():
		return ""
	for part: String in normalized.split("_", true):
		if part.is_empty():
			return ""
		for index: int in part.length():
			var code: int = part.unicode_at(index)
			if not ((code >= 97 and code <= 122) or (code >= 48 and code <= 57)):
				return ""
	return normalized

func _valid_messages(messages: Dictionary) -> bool:
	for key: Variant in messages:
		if not key is String or key.is_empty():
			return false
		var entry: Variant = messages[key]
		if entry is String:
			continue
		if not entry is Dictionary or not entry.has("other"):
			return false
		for form: Variant in entry:
			if not form is String or not PLURAL_FORMS.has(form) or not entry[form] is String:
				return false
	return true

func _lookup_chain() -> Array[String]:
	var result: Array[String] = []
	for root: String in [_locale, _fallback_locale]:
		var candidate: String = root
		while not candidate.is_empty():
			if _catalogs.has(candidate) and not result.has(candidate):
				result.append(candidate)
			var separator: int = candidate.rfind("_")
			candidate = candidate.left(separator) if separator >= 0 else ""
	return result

func _plural_form(count: int, rule: String) -> String:
	# Absolute remainders also handle INT64_MIN without overflowing abs(count).
	var last_digit: int = absi(count % 10)
	var last_two: int = absi(count % 100)
	var is_one: bool = count == 1 or count == -1
	match rule:
		"other":
			return "other"
		"zero_one_other":
			return "one" if count == 0 or is_one else "other"
		"slavic":
			if last_digit == 1 and last_two != 11:
				return "one"
			if last_digit >= 2 and last_digit <= 4 and (last_two < 12 or last_two > 14):
				return "few"
			return "many"
		"arabic":
			if count == 0:
				return "zero"
			if is_one:
				return "one"
			if count == 2 or count == -2:
				return "two"
			if last_two >= 3 and last_two <= 10:
				return "few"
			if last_two >= 11:
				return "many"
			return "other"
	return "one" if is_one else "other"
