/*
	Rune Content Pipeline (rcp) asset copying: copies static assets
	into the configured content directory with cache-based skip.
*/
package rcp

import "core:fmt"
import "core:os"
import "core:path/filepath"

/*
	Copy an asset file into the pipeline's content directory.
	Skips copying when the source file and destination path match an existing cache entry.
	Exits the build process with status 1 if copying or setup fails.

	* p - Content pipeline
	* asset_path - Path to the source asset file
*/
copy_asset :: proc(p: Pipeline, asset_path: string) {
	copied, err := copy_asset_impl(p, asset_path)
	if err != nil {
		#partial switch e in err {
		case RCP_Error:
			switch e {
			case .Asset_Source_Not_Found:
				fmt.eprintfln("Asset source does not exist: %s", asset_path)
			case .Asset_Is_Directory:
				fmt.eprintfln("Asset source is a directory, expected a file: %s", asset_path)
			case .Shader_Source_Not_Found, .Shader_Compiler_Not_Found, .Shader_Compilation_Failed:
				fmt.eprintfln("Failed to copy asset %s: %v", asset_path, err)
			}
		case:
			fmt.eprintfln("Failed to copy asset %s: %v", asset_path, err)
		}
		os.exit(1)
	}

	if copied {
		fmt.printfln("[Copied]: %s", filepath.base(asset_path))
	}
}

@(private="package")
copy_asset_impl :: proc(p: Pipeline, asset_path: string) -> (bool, Error) {
	if asset_path == "" || !os.exists(asset_path) {
		return false, .Asset_Source_Not_Found
	}
	if os.is_dir(asset_path) {
		return false, .Asset_Is_Directory
	}

	content_dir, dir_err := resolve_content_dir(p)
	if dir_err != nil do return false, dir_err
	defer delete(content_dir)

	if mk_err := os.make_directory_all(content_dir); mk_err != nil && mk_err != .Exist {
		return false, mk_err
	}

	out_path, out_err := filepath.join({content_dir, filepath.base(asset_path)})
	if out_err != nil do return false, out_err
	defer delete(out_path)

	cache_dir, cache_dir_err := resolve_cache_dir()
	if cache_dir_err != nil do return false, cache_dir_err
	defer delete(cache_dir)

	asset_hash, hash_err := compute_copy_hash(asset_path, out_path)
	if hash_err != nil do return false, hash_err
	defer delete(asset_hash)

	if is_cached(cache_dir, asset_hash, out_path) {
		return false, nil
	}

	if copy_err := os.copy_file(out_path, asset_path); copy_err != nil {
		return false, copy_err
	}

	if write_err := write_cache_entry(cache_dir, asset_hash); write_err != nil {
		return false, write_err
	}

	return true, nil
}
