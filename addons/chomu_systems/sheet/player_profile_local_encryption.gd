extends RefCounted
class_name ChomuPlayerProfileLocalEncryption
## S-39: authenticated local profile envelopes, independent of scenes and rendering.
## Supply a persistent, random 32-byte key from outside the save file. This deters
## casual editing, not an attacker controlling the client/key, replay, or rollback.
## Uses native AES-256-CBC + PKCS#7, encrypt-then-HMAC-SHA256, and HKDF-SHA256
## domain-separated keys. Native crypto permits platform acceleration; no GDScript
## AES/NEON loop or password KDF is used. Passwords are NOT accepted as keys.
## V1 bytes: ASCII CHOMUP01 (8), random salt (16), random IV (16), ciphertext
## (16-byte multiple, at least 16), HMAC (32). The MAC covers header + ciphertext.
## HKDF info also binds the caller's context (e.g. game/account/profile identifier).
## Payload: Godot var_to_bytes Dictionary (no objects), then PKCS#7 padding.
## Allowed values: null, bool, int, finite float, String, PackedByteArray, Array,
## and Dictionary with String keys. Maximum nesting is 32; cyclic data is rejected.
## Envelopes are versioned; Godot Variant wire compatibility is additionally needed.
## Results always have ok, error (Godot Error), message; success adds envelope or
## profile. Persist envelope as raw bytes. No file I/O or plaintext fallback occurs.

const FORMAT_VERSION: int = 1
const DEFAULT_MAX_PROFILE_BYTES: int = 1024 * 1024
const HARD_MAX_PROFILE_BYTES: int = 16 * 1024 * 1024
const HEADER_BYTES: int = 40
const TAG_BYTES: int = 32
const BLOCK_BYTES: int = 16
const MAGIC: String = "CHOMUP01"

var _master_key: PackedByteArray = PackedByteArray()
var _context: String = ""
var _max_profile_bytes: int = DEFAULT_MAX_PROFILE_BYTES

## Generate a key with the OS-backed cryptographic RNG, never a seeded game RNG.
## Persist this separately using the application's platform-appropriate key storage.
static func generate_key() -> PackedByteArray:
	return Crypto.new().generate_random_bytes(32)

## Atomically configure a raw 256-bit key, context (at most 1024 UTF-8 bytes), and
## payload cap (64 bytes..16 MiB). Defaults favor mobile RAM. Failure preserves state.
func configure(master_key: PackedByteArray, context: String = "", max_profile_bytes: int = DEFAULT_MAX_PROFILE_BYTES) -> Error:
	if master_key.size() != 32 or context.length() > 1024:
		return ERR_INVALID_PARAMETER
	if context.to_utf8_buffer().size() > 1024:
		return ERR_INVALID_PARAMETER
	if max_profile_bytes < 64 or max_profile_bytes > HARD_MAX_PROFILE_BYTES:
		return ERR_INVALID_PARAMETER
	_master_key = master_key.duplicate()
	_context = context
	_max_profile_bytes = max_profile_bytes
	return OK

## Whether encryption/decryption currently has a key.
func is_configured() -> bool:
	return _master_key.size() == 32

## Release our key reference. Engine-managed copies cannot guarantee secure erasure.
func clear_key() -> void:
	_master_key.fill(0)
	_master_key = PackedByteArray()

## Export non-secret configuration only. This intentionally cannot unlock a save.
func save_state() -> Dictionary:
	return {"version": FORMAT_VERSION, "context": _context, "max_profile_bytes": _max_profile_bytes}

## Restore configuration, explicitly resupplying the external key. Invalid state
## or key leaves the current instance untouched. No key appears in exported state.
func load_state(state: Dictionary, master_key: PackedByteArray) -> Error:
	if typeof(state.get("version")) != TYPE_INT or state.get("version") != FORMAT_VERSION:
		return ERR_INVALID_DATA
	if typeof(state.get("context")) != TYPE_STRING or typeof(state.get("max_profile_bytes")) != TYPE_INT:
		return ERR_INVALID_DATA
	return configure(master_key, state["context"], state["max_profile_bytes"])

## Encrypt a supported Dictionary. Repeated plaintext gets different envelopes.
## Preflight conservatively budgets Variant storage before serialization; documents
## very near the cap may be rejected even if their serialized form would fit.
func encrypt_profile(profile: Dictionary) -> Dictionary:
	if not is_configured():
		return _failure(ERR_UNCONFIGURED, "Configure an external key first.")
	var budget: Array[int] = [_max_profile_bytes]
	if not _valid_value(profile, 0, budget):
		return _failure(ERR_INVALID_DATA, "Unsupported, too deep, or oversized profile.")
	var payload: PackedByteArray = var_to_bytes(profile)
	if payload.size() > _max_profile_bytes:
		return _failure(ERR_INVALID_DATA, "Profile exceeds the payload cap.")
	var crypto := Crypto.new()
	var salt: PackedByteArray = crypto.generate_random_bytes(16)
	var iv: PackedByteArray = crypto.generate_random_bytes(16)
	if salt.size() != 16 or iv.size() != 16:
		return _failure(ERR_CANT_CREATE, "Cryptographic random generation failed.")
	var keys: Array[PackedByteArray] = _derive_keys(salt)
	var padding: int = BLOCK_BYTES - payload.size() % BLOCK_BYTES
	for unused in padding:
		payload.append(padding)
	var aes := AESContext.new()
	var start_error: Error = aes.start(AESContext.MODE_CBC_ENCRYPT, keys[0], iv)
	if start_error != OK:
		return _failure(start_error, "AES initialization failed.")
	var ciphertext: PackedByteArray = aes.update(payload)
	aes.finish()
	if ciphertext.size() != payload.size():
		return _failure(ERR_CANT_CREATE, "AES encryption failed.")
	var envelope: PackedByteArray = MAGIC.to_ascii_buffer()
	envelope.append_array(salt)
	envelope.append_array(iv)
	envelope.append_array(ciphertext)
	envelope.append_array(crypto.hmac_digest(HashingContext.HASH_SHA256, keys[1], envelope))
	return {"ok": true, "error": OK, "message": "", "envelope": envelope}

## Authenticate before decrypting/deserializing. Wrong keys, context, and tampering
## share ERR_UNAUTHORIZED; malformed framing/payload uses ERR_INVALID_DATA.
## Caps are checked before copying ciphertext. bytes_to_var never enables objects.
func decrypt_profile(envelope: PackedByteArray) -> Dictionary:
	if not is_configured():
		return _failure(ERR_UNCONFIGURED, "Configure an external key first.")
	var cipher_bytes: int = envelope.size() - HEADER_BYTES - TAG_BYTES
	if cipher_bytes < BLOCK_BYTES or cipher_bytes % BLOCK_BYTES != 0:
		return _failure(ERR_INVALID_DATA, "Invalid envelope length.")
	if cipher_bytes > _max_profile_bytes + BLOCK_BYTES:
		return _failure(ERR_INVALID_DATA, "Envelope exceeds the payload cap.")
	if envelope.slice(0, 8) != MAGIC.to_ascii_buffer():
		return _failure(ERR_INVALID_DATA, "Unknown envelope format/version.")
	var keys: Array[PackedByteArray] = _derive_keys(envelope.slice(8, 24))
	var tag_offset: int = envelope.size() - TAG_BYTES
	var crypto := Crypto.new()
	var expected_tag: PackedByteArray = crypto.hmac_digest(HashingContext.HASH_SHA256, keys[1], envelope.slice(0, tag_offset))
	if not crypto.constant_time_compare(expected_tag, envelope.slice(tag_offset)):
		return _failure(ERR_UNAUTHORIZED, "Envelope authentication failed.")
	var aes := AESContext.new()
	var start_error: Error = aes.start(AESContext.MODE_CBC_DECRYPT, keys[0], envelope.slice(24, HEADER_BYTES))
	if start_error != OK:
		return _failure(start_error, "AES initialization failed.")
	var payload: PackedByteArray = aes.update(envelope.slice(HEADER_BYTES, tag_offset))
	aes.finish()
	if payload.size() != cipher_bytes:
		return _failure(ERR_INVALID_DATA, "Invalid encrypted payload.")
	var padding: int = payload[payload.size() - 1]
	if padding < 1 or padding > BLOCK_BYTES:
		return _failure(ERR_INVALID_DATA, "Invalid encrypted payload.")
	for offset in padding:
		if payload[payload.size() - 1 - offset] != padding:
			return _failure(ERR_INVALID_DATA, "Invalid encrypted payload.")
	payload.resize(payload.size() - padding)
	if payload.size() > _max_profile_bytes:
		return _failure(ERR_INVALID_DATA, "Profile exceeds the payload cap.")
	var profile: Variant = bytes_to_var(payload)
	var budget: Array[int] = [_max_profile_bytes]
	if typeof(profile) != TYPE_DICTIONARY or not _valid_value(profile, 0, budget):
		return _failure(ERR_INVALID_DATA, "Invalid profile data.")
	# Require the exact Variant encoding produced by this API (no trailing bytes).
	if var_to_bytes(profile) != payload:
		return _failure(ERR_INVALID_DATA, "Noncanonical profile payload.")
	return {"ok": true, "error": OK, "message": "", "profile": profile}

func _derive_keys(salt: PackedByteArray) -> Array[PackedByteArray]:
	var crypto := Crypto.new()
	# HKDF-Extract(salt, IKM); each 32-byte expand needs one HMAC block.
	var prk: PackedByteArray = crypto.hmac_digest(HashingContext.HASH_SHA256, salt, _master_key)
	var enc_info: PackedByteArray = "CHoMU S-39 encryption".to_ascii_buffer()
	var mac_info: PackedByteArray = "CHoMU S-39 authentication".to_ascii_buffer()
	enc_info.append(0)
	mac_info.append(0)
	enc_info.append_array(_context.to_utf8_buffer())
	mac_info.append_array(_context.to_utf8_buffer())
	enc_info.append(1)
	mac_info.append(1)
	return [crypto.hmac_digest(HashingContext.HASH_SHA256, prk, enc_info), crypto.hmac_digest(HashingContext.HASH_SHA256, prk, mac_info)]

func _valid_value(value: Variant, depth: int, budget: Array[int]) -> bool:
	if depth > 32:
		return false
	budget[0] -= 8
	if budget[0] < 0:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT:
			return true
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_STRING:
			var text_value: String = value
			budget[0] -= text_value.length() * 4 + 8
		TYPE_PACKED_BYTE_ARRAY:
			var bytes_value: PackedByteArray = value
			budget[0] -= bytes_value.size() + 8
		TYPE_ARRAY:
			var array_value: Array = value
			if array_value.size() * 8 > budget[0]:
				return false
			for element in array_value:
				if not _valid_value(element, depth + 1, budget):
					return false
		TYPE_DICTIONARY:
			var dictionary_value: Dictionary = value
			if dictionary_value.size() * 16 > budget[0]:
				return false
			for entry_key in dictionary_value:
				if typeof(entry_key) != TYPE_STRING:
					return false
				if not _valid_value(entry_key, depth + 1, budget) or not _valid_value(dictionary_value[entry_key], depth + 1, budget):
					return false
		_:
			return false
	return budget[0] >= 0

static func _failure(error_code: Error, message: String) -> Dictionary:
	return {"ok": false, "error": error_code, "message": message}
