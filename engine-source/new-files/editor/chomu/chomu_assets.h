/**************************************************************************/
/*  chomu_assets.h                                                        */
/**************************************************************************/
/* CHoMU Engine 1.3: access to the content bundled with the editor        */
/* (Looks pack, project templates).                                       */
/*                                                                        */
/* Android: files live in the editor APK under assets/chomu/... and are   */
/* read through the AAssetManager (FileAccessAndroid).                    */
/* Desktop (Linux test builds): files live next to the executable in      */
/* <exe dir>/chomu_assets/...                                             */
/**************************************************************************/

#pragma once

#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/os/os.h"
#include "core/string/ustring.h"

#ifdef ANDROID_ENABLED
#include "platform/android/file_access_android.h"
#endif

// Opens a bundled CHoMU file for reading. p_rel is relative to the bundle root, e.g. "templates/index.json".
static inline Ref<FileAccess> chomu_asset_open(const String &p_rel) {
#ifdef ANDROID_ENABLED
	Ref<FileAccessAndroid> fa;
	fa.instantiate();
	if (fa->open_internal("chomu/" + p_rel, FileAccess::READ) == OK) {
		return fa;
	}
#endif
	const String desktop = OS::get_singleton()->get_executable_path().get_base_dir().path_join("chomu_assets").path_join(p_rel);
	if (FileAccess::exists(desktop)) {
		return FileAccess::open(desktop, FileAccess::READ);
	}
	return Ref<FileAccess>();
}

static inline bool chomu_asset_exists(const String &p_rel) {
	return chomu_asset_open(p_rel).is_valid();
}

static inline String chomu_asset_get_as_text(const String &p_rel) {
	Ref<FileAccess> fa = chomu_asset_open(p_rel);
	if (fa.is_null()) {
		return String();
	}
	return fa->get_as_utf8_string();
}

// Copies one bundled file to an absolute path on disk (streamed in 1 MiB chunks).
static inline Error chomu_asset_copy(const String &p_rel, const String &p_dst) {
	Ref<FileAccess> src = chomu_asset_open(p_rel);
	if (src.is_null()) {
		return ERR_FILE_NOT_FOUND;
	}
	DirAccess::make_dir_recursive_absolute(p_dst.get_base_dir());
	Ref<FileAccess> dst = FileAccess::open(p_dst, FileAccess::WRITE);
	if (dst.is_null()) {
		return ERR_FILE_CANT_WRITE;
	}
	Vector<uint8_t> buf;
	buf.resize(1 << 20);
	while (true) {
		const uint64_t n = src->get_buffer(buf.ptrw(), buf.size());
		if (n == 0 || n == (uint64_t)-1) {
			break;
		}
		dst->store_buffer(buf.ptr(), n);
		if (n < (uint64_t)buf.size()) {
			break;
		}
	}
	return OK;
}

// Mirrors a bundled folder (listed in <p_rel_dir>/manifest.txt, one relative path per line) into p_dst_dir.
// Skipped when <p_dst_dir>/.chomu_stamp already matches p_stamp (so it runs once per CHoMU version).
static inline int chomu_asset_sync_dir(const String &p_rel_dir, const String &p_dst_dir, const String &p_stamp) {
	const String manifest = chomu_asset_get_as_text(p_rel_dir.path_join("manifest.txt"));
	if (manifest.is_empty()) {
		return -1;
	}
	const String stamp = p_stamp + ":" + itos(manifest.hash());
	const String stamp_path = p_dst_dir.path_join(".chomu_stamp");
	if (FileAccess::exists(stamp_path) && FileAccess::get_file_as_string(stamp_path).strip_edges() == stamp) {
		return 0;
	}
	int copied = 0;
	const PackedStringArray lines = manifest.split("\n", false);
	for (const String &line : lines) {
		const String rel = line.strip_edges();
		if (rel.is_empty() || rel.begins_with("#") || rel.contains("..")) {
			continue;
		}
		if (chomu_asset_copy(p_rel_dir.path_join(rel), p_dst_dir.path_join(rel)) == OK) {
			copied++;
		}
	}
	Ref<FileAccess> st = FileAccess::open(stamp_path, FileAccess::WRITE);
	if (st.is_valid()) {
		st->store_string(stamp);
	}
	return copied;
}
