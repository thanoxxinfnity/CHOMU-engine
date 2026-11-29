extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/player_profile_local_encryption.gd")

func run(t: Node) -> void:
	var key: PackedByteArray = PackedByteArray()
	for index in 32:
		key.append(index)
	var box := Impl.new()
	var unconfigured: bool = box.encrypt_profile({})["error"] == ERR_UNCONFIGURED
	unconfigured = unconfigured and box.decrypt_profile(PackedByteArray())["error"] == ERR_UNCONFIGURED
	var setup: bool = box.configure(key, "game/account/profile") == OK
	var profile: Dictionary = {
		"player": "Pilot \u2603",
		"xp": 9223372036854775806,
		"level": 12,
		"health": 37.5,
		"alive": true,
		"optional": null,
		"inventory": [{"item": "sword", "count": 2}, "map"],
		"flags": PackedByteArray([0, 1, 255]),
	}
	var encrypted: Dictionary = box.encrypt_profile(profile)
	var envelope: PackedByteArray = encrypted.get("envelope", PackedByteArray())
	var decoded: Dictionary = box.decrypt_profile(envelope)
	t.check("S-39 typed nested profile round trip", setup and encrypted["ok"] and decoded.get("profile") == profile, "Preserves int64, UTF-8, nested containers and byte arrays")

	var again: Dictionary = box.encrypt_profile(profile)
	var other_envelope: PackedByteArray = again.get("envelope", PackedByteArray())
	var random_key: PackedByteArray = Impl.generate_key()
	var randomness: bool = envelope != other_envelope and envelope.slice(8, 24) != other_envelope.slice(8, 24)
	randomness = randomness and envelope.slice(24, 40) != other_envelope.slice(24, 40)
	randomness = randomness and random_key.size() == 32 and random_key != Impl.generate_key()
	t.check("S-39 fresh cryptographic material", randomness and box.decrypt_profile(other_envelope).get("profile") == profile, "Distinct salt, IV and generated keys")

	var rejects_tampering: bool = true
	for offset in [8, 24, 40, envelope.size() - 1]:
		var edited: PackedByteArray = envelope.duplicate()
		edited[offset] = edited[offset] ^ 1
		var rejected: Dictionary = box.decrypt_profile(edited)
		rejects_tampering = rejects_tampering and rejected["error"] == ERR_UNAUTHORIZED and not rejected.has("profile")
	t.check("S-39 authenticate all envelope regions", rejects_tampering, "Salt, IV, ciphertext and tag corruption fail closed")

	var wrong := Impl.new()
	wrong.configure(Impl.generate_key(), "game/account/profile")
	var binding: bool = wrong.decrypt_profile(envelope)["error"] == ERR_UNAUTHORIZED
	wrong.configure(key, "game/account/another-profile")
	binding = binding and wrong.decrypt_profile(envelope)["error"] == ERR_UNAUTHORIZED
	t.check("S-39 key and profile context binding", binding, "Cross-key and cross-profile substitution rejected")

	var bad_magic: PackedByteArray = envelope.duplicate()
	bad_magic[7] = 50
	var appended: PackedByteArray = envelope.duplicate()
	appended.append(0)
	var framing: bool = box.decrypt_profile(bad_magic)["error"] == ERR_INVALID_DATA
	framing = framing and box.decrypt_profile(appended)["error"] == ERR_INVALID_DATA
	for byte_count in [0, 7, 40, 72, 87, envelope.size() - 1, envelope.size() - 16]:
		framing = framing and not box.decrypt_profile(envelope.slice(0, byte_count))["ok"]
	t.check("S-39 malformed framing and version", framing, "Empty, short, truncated, extended and unknown-version envelopes rejected")

	var state: Dictionary = box.save_state()
	var restored := Impl.new()
	var state_ok: bool = state.keys().size() == 3 and not state.has("key")
	state_ok = state_ok and restored.load_state(state, key) == OK and restored.decrypt_profile(envelope).get("profile") == profile
	state_ok = state_ok and restored.load_state({"version": 2}, key) == ERR_INVALID_DATA
	state_ok = state_ok and restored.configure(PackedByteArray([1]), "broken") == ERR_INVALID_PARAMETER
	state_ok = state_ok and restored.save_state() == state and restored.decrypt_profile(envelope)["ok"]
	restored.clear_key()
	state_ok = state_ok and not restored.is_configured() and restored.decrypt_profile(envelope)["error"] == ERR_UNCONFIGURED
	t.check("S-39 nonsecret state and key lifecycle", state_ok and unconfigured, "Explicit external key restore, atomic rejection, and key clearing")

	var invalid: bool = not box.encrypt_profile({"object": RefCounted.new()})["ok"]
	invalid = invalid and not box.encrypt_profile({1: "nonstring key"})["ok"]
	invalid = invalid and not box.encrypt_profile({"bad": NAN})["ok"] and not box.encrypt_profile({"bad": INF})["ok"]
	var nested: Array = []
	for unused in 34:
		nested = [nested]
	invalid = invalid and not box.encrypt_profile({"deep": nested})["ok"]
	var cycle: Array = []
	cycle.append(cycle)
	invalid = invalid and not box.encrypt_profile({"cycle": cycle})["ok"]
	cycle.clear()
	t.check("S-39 reject unsafe or unbounded data", invalid, "Objects, nonstring keys, nonfinite numbers, depth and cycles")

	var small := Impl.new()
	small.configure(key, "game/account/profile", 128)
	var small_result: Dictionary = small.encrypt_profile({"n": 1})
	var limits: bool = small_result["ok"] and small.decrypt_profile(small_result["envelope"])["ok"]
	limits = limits and not small.encrypt_profile({"large": "x".repeat(129)})["ok"]
	limits = limits and small.decrypt_profile(envelope)["error"] == ERR_INVALID_DATA
	limits = limits and small.configure(key, "", 63) == ERR_INVALID_PARAMETER
	limits = limits and small.configure(key, "", Impl.HARD_MAX_PROFILE_BYTES + 1) == ERR_INVALID_PARAMETER
	limits = limits and small.configure(key, "\u2603".repeat(342)) == ERR_INVALID_PARAMETER
	t.check("S-39 mobile payload and context limits", limits, "Bounded encryption/decryption, configuration and UTF-8 context")

	# Verify the published envelope contract without calling implementation helpers.
	var crypto := Crypto.new()
	var prk: PackedByteArray = crypto.hmac_digest(HashingContext.HASH_SHA256, envelope.slice(8, 24), key)
	var enc_info: PackedByteArray = "CHoMU S-39 encryption".to_ascii_buffer()
	var mac_info: PackedByteArray = "CHoMU S-39 authentication".to_ascii_buffer()
	enc_info.append(0)
	mac_info.append(0)
	enc_info.append_array("game/account/profile".to_utf8_buffer())
	mac_info.append_array("game/account/profile".to_utf8_buffer())
	enc_info.append(1)
	mac_info.append(1)
	var enc_key: PackedByteArray = crypto.hmac_digest(HashingContext.HASH_SHA256, prk, enc_info)
	var mac_key: PackedByteArray = crypto.hmac_digest(HashingContext.HASH_SHA256, prk, mac_info)
	var tag_offset: int = envelope.size() - 32
	var wire_ok: bool = envelope.slice(0, 8).get_string_from_ascii() == "CHOMUP01"
	wire_ok = wire_ok and crypto.constant_time_compare(envelope.slice(tag_offset), crypto.hmac_digest(HashingContext.HASH_SHA256, mac_key, envelope.slice(0, tag_offset)))
	var aes := AESContext.new()
	var aes_error: Error = aes.start(AESContext.MODE_CBC_DECRYPT, enc_key, envelope.slice(24, 40))
	var raw: PackedByteArray = aes.update(envelope.slice(40, tag_offset))
	aes.finish()
	var padding: int = raw[raw.size() - 1]
	wire_ok = wire_ok and aes_error == OK and padding >= 1 and padding <= 16
	for offset in padding:
		wire_ok = wire_ok and raw[raw.size() - 1 - offset] == padding
	raw.resize(raw.size() - padding)
	wire_ok = wire_ok and raw == var_to_bytes(profile)
	t.check("S-39 documented wire format interoperability", wire_ok, "Independently derive AES/HMAC keys, verify tag, decrypt and check padding")

	# Re-sign an IV change to reach padding validation after successful authentication.
	var empty_result: Dictionary = box.encrypt_profile({})
	var empty_ok: bool = box.decrypt_profile(empty_result["envelope"]).get("profile") == {}
	var invalid_padding: PackedByteArray = empty_result["envelope"].duplicate()
	var empty_prk: PackedByteArray = crypto.hmac_digest(HashingContext.HASH_SHA256, invalid_padding.slice(8, 24), key)
	var empty_mac_key: PackedByteArray = crypto.hmac_digest(HashingContext.HASH_SHA256, empty_prk, mac_info)
	# Empty Dictionary Variant is 8 bytes: flipping the last IV byte turns padding 8 into 0.
	invalid_padding[39] = invalid_padding[39] ^ 8
	invalid_padding.resize(invalid_padding.size() - 32)
	invalid_padding.append_array(crypto.hmac_digest(HashingContext.HASH_SHA256, empty_mac_key, invalid_padding))
	var padding_result: Dictionary = box.decrypt_profile(invalid_padding)
	t.check("S-39 empty profile and authenticated padding rejection", empty_ok and padding_result["error"] == ERR_INVALID_DATA and not padding_result.has("profile"), "empty=%s, padding_error=%s; invalid PKCS#7 never deserializes" % [empty_ok, padding_result["error"]])
