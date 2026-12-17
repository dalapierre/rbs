/*
	Rune Content Pipeline (rcp) asset copying: copies static asset files
	or directories into the configured content directory with cache-based skip.
*/
package rcp

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"

/*
	Copy an asset file or directory into the pipeline's content directory.
	Skips copying files whose source contents and destination path match an existing cache entry.
	Exits the build process with status 1 if copying or setup fails.

	* p - Content pipeline
	* asset_path - Path to the source asset file or directory
	* dest_dir - Optional subdirectory inside the content directory (e.g. "sprites")
*/
copy_asset :: proc(p: Pipeline, asset_path: string, dest_dir := "") {
	copied, err := copy_asset_impl(p, asset_path, dest_dir)
	if err != nil {
		#partial switch e in err {
		case RCP_Error:
			switch e {
			case .Asset_Source_Not_Found:
				fmt.eprintfln("Asset source does not exist: %s", asset_path)
			case .Shader_Source_Not_Found, .Shader_Compiler_Not_Found, .Shader_Compilation_Failed:
				fmt.eprintfln("Failed to copy asset %s: %v", asset_path, err)
			}
		case:
			fmt.eprintfln("Failed to copy asset %s: %v", asset_path, err)
		}
		os.exit(1)
	}

	if copied {
		clean_src := strings.trim_right(asset_path, "/\\")
		if clean_src == "" do clean_src = asset_path
		fmt.printfln("[Copied]: %s", filepath.base(clean_src))
	}
}

@(private="package")
copy_asset_impl :: proc(p: Pipeline, asset_path: string, dest_dir := "") -> (bool, Error) {
	if asset_path == "" || !os.exists(asset_path) {
		return false, .Asset_Source_Not_Found
	}

	content_dir, dir_err := resolve_content_dir(p)
	if dir_err != nil do return false, dir_err
	defer delete(content_dir)

	target_dir := content_dir
	target_dir_alloc := false
	if dest_dir != "" {
		joined, join_err := filepath.join({content_dir, dest_dir})
		if join_err != nil do return false, join_err
		target_dir = joined
		target_dir_alloc = true
	}
	defer if target_dir_alloc do delete(target_dir)

	clean_src := strings.trim_right(asset_path, "/\\")
	if clean_src == "" do clean_src = asset_path

	out_path, out_err := filepath.join({target_dir, filepath.base(clean_src)})
	if out_err != nil do return false, out_err
	defer delete(out_path)

	cache_dir, cache_dir_err := resolve_cache_dir()
	if cache_dir_err != nil do return false, cache_dir_err
	defer delete(cache_dir)

	if os.is_dir(asset_path) {
		return copy_dir_recursive(asset_path, out_path, cache_dir)
	}

	if mk_err := os.make_directory_all(target_dir); mk_err != nil && mk_err != .Exist {
		return false, mk_err
	}

	return copy_file_cached(asset_path, out_path, cache_dir)
}

@(private="file")
copy_file_cached :: proc(src_path: string, out_path: string, cache_dir: string) -> (bool, Error) {
	asset_hash, hash_err := compute_copy_hash(src_path, out_path)
	if hash_err != nil do return false, hash_err
	defer delete(asset_hash)

	if is_cached(cache_dir, asset_hash, out_path) {
		return false, nil
	}

	if copy_err := os.copy_file(out_path, src_path); copy_err != nil {
		return false, copy_err
	}

	if write_err := write_cache_entry(cache_dir, asset_hash); write_err != nil {
		return false, write_err
	}

	return true, nil
}

@(private="file")
copy_dir_recursive :: proc(src_dir: string, dst_dir: string, cache_dir: string) -> (bool, Error) {
	if mk_err := os.make_directory_all(dst_dir); mk_err != nil && mk_err != .Exist {
		return false, mk_err
	}

	dir, open_err := os.open(src_dir)
	if open_err != nil do return false, open_err
	defer os.close(dir)

	files, read_err := os.read_dir(dir, -1, context.allocator)
	if read_err != nil do return false, read_err
	defer os.file_info_slice_delete(files, context.allocator)

	any_copied := false
	for file in files {
		child_dst, join_err := filepath.join({dst_dir, file.name})
		if join_err != nil do return false, join_err
		defer delete(child_dst)

		if os.is_dir(file.fullpath) {
			sub_copied, sub_err := copy_dir_recursive(file.fullpath, child_dst, cache_dir)
			if sub_err != nil do return false, sub_err
			if sub_copied do any_copied = true
		} else {
			file_copied, file_err := copy_file_cached(file.fullpath, child_dst, cache_dir)
			if file_err != nil do return false, file_err
			if file_copied do any_copied = true
		}
	}

	return any_copied, nil
}
