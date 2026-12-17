/*
	Rune Content Pipeline (rcp) pipeline: output/content directory
	configuration and shared pipeline errors.
*/
package rcp

import "base:runtime"
import "core:os"
import "core:path/filepath"
import "core:strings"

RCP_Error :: enum {
	Shader_Source_Not_Found,
	Shader_Compiler_Not_Found,
	Shader_Compilation_Failed,
	Asset_Source_Not_Found,
	Asset_Is_Directory,
}

Error :: union #shared_nil {
	os.Error,
	RCP_Error,
	runtime.Allocator_Error,
}

Pipeline :: struct {
	output_dir:  string,
	content_dir: string,
}

/*
	Initialize a content pipeline.

	* output_dir - Base output directory (e.g. "bin")
	* content_dir - Content subdirectory inside output_dir (default "content"; "" for output_dir directly)

	returns the initialized content pipeline
*/
init_pipeline :: proc(output_dir := "", content_dir := "content") -> Pipeline {
	return {
		output_dir  = output_dir,
		content_dir = content_dir,
	}
}

@(private="package")
resolve_content_dir :: proc(p: Pipeline, allocator := context.allocator) -> (string, Error) {
	if p.content_dir != "" && filepath.is_abs(p.content_dir) {
		return strings.clone(p.content_dir, allocator), nil
	}

	target: string
	joined_target: string
	if p.output_dir != "" && p.content_dir != "" {
		joined, join_err := filepath.join({p.output_dir, p.content_dir}, allocator)
		if join_err != nil do return "", join_err
		joined_target = joined
		target = joined_target
	} else if p.output_dir != "" {
		target = p.output_dir
	} else {
		target = p.content_dir
	}
	defer if joined_target != "" do delete(joined_target, allocator)

	if target != "" && filepath.is_abs(target) {
		return strings.clone(target, allocator), nil
	}

	root, root_err := get_build_root(allocator)
	if root_err != nil do return "", root_err
	if target == "" {
		return root, nil
	}
	defer delete(root, allocator)

	return filepath.join({root, target}, allocator)
}

@(private="package")
get_build_root :: proc(allocator := context.allocator) -> (string, Error) {
	exe_abs, abs_err := filepath.abs(os.args[0], allocator)
	if abs_err != nil do return "", abs_err
	defer delete(exe_abs, allocator)

	return strings.clone(filepath.dir(exe_abs), allocator), nil
}
