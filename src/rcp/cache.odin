/*
	Rune Content Pipeline (rcp) asset cache: hashes source contents
	and build parameters into .rcp-cache/{hash} to skip unchanged rebuilds.
*/
package rcp

import "core:crypto/sha2"
import "core:encoding/hex"
import "core:fmt"
import "core:os"
import "core:path/filepath"

@(private="file")
CACHE_DIR_NAME :: ".rcp-cache"

@(private="package")
resolve_cache_dir :: proc(allocator := context.allocator) -> (string, Error) {
	root, err := get_build_root(allocator)
	if err != nil do return "", err
	defer delete(root, allocator)

	return filepath.join({root, CACHE_DIR_NAME}, allocator)
}

@(private="file")
hash_file_with_meta :: proc(
	source_path: string,
	meta: string,
	allocator := context.allocator,
) -> (string, Error) {
	data, read_err := os.read_entire_file(source_path, allocator)
	if read_err != nil do return "", read_err
	defer delete(data, allocator)

	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.update(&ctx, transmute([]u8)meta)

	digest: [sha2.DIGEST_SIZE_256]u8
	sha2.final(&ctx, digest[:])

	encoded := hex.encode(digest[:], allocator)
	return string(encoded), nil
}

@(private="package")
compute_asset_hash :: proc(
	source_path: string,
	out_path: string,
	stage: Shader_Stage,
	format: Shader_Format,
	compiler: Shader_Compiler = .Auto,
	allocator := context.allocator,
) -> (string, Error) {
	meta := fmt.tprintf("|%s|%v|%v|%v", out_path, stage, format, compiler)
	return hash_file_with_meta(source_path, meta, allocator)
}

@(private="package")
compute_copy_hash :: proc(
	source_path: string,
	out_path: string,
	allocator := context.allocator,
) -> (string, Error) {
	meta := fmt.tprintf("|copy|%s", out_path)
	return hash_file_with_meta(source_path, meta, allocator)
}

@(private="package")
is_cached :: proc(cache_dir: string, asset_hash: string, out_path: string) -> bool {
	if !os.exists(out_path) do return false

	cache_file, join_err := filepath.join({cache_dir, asset_hash})
	if join_err != nil do return false
	defer delete(cache_file)

	return os.exists(cache_file)
}

@(private="package")
write_cache_entry :: proc(cache_dir: string, asset_hash: string) -> Error {
	if mk_err := os.make_directory_all(cache_dir); mk_err != nil && mk_err != .Exist {
		return mk_err
	}

	cache_file, join_err := filepath.join({cache_dir, asset_hash})
	if join_err != nil do return join_err
	defer delete(cache_file)

	return os.write_entire_file(cache_file, "")
}
