/*
	Rune Content Pipeline (rcp) shader compilation: compiles shader
	sources to bytecode formats in the configured content directory.
*/
package rcp

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"

Shader_Format :: enum {
	SPIRV,
	DXIL,
	DXBC,
	MSL,
}

Shader_Compiler :: enum {
	Auto,
	Shadercross,
	Glslc,
	Glslang,
	Dxc,
}

Shader_Stage :: enum {
	Vertex,
	Fragment,
	Compute,
}

/*
	Compile a shader source file into the pipeline's content directory.
	Exits the build process with status 1 if compilation or setup fails.

	* p - Content pipeline
	* shader_path - Path to the source shader file
	* stage - Shader pipeline stage (.Vertex, .Fragment, or .Compute)
	* format - Target shader bytecode format (e.g. .SPIRV)
	* compiler - Shader compiler to use (default .Auto)
*/
compile_shader :: proc(
	p: Pipeline,
	shader_path: string,
	stage: Shader_Stage,
	format: Shader_Format,
	compiler: Shader_Compiler = .Auto,
) {
	if shader_path == "" || !os.exists(shader_path) {
		fmt.eprintfln("Shader source does not exist: %s", shader_path)
		os.exit(1)
	}

	content_dir, dir_err := resolve_content_dir(p)
	if dir_err != nil {
		fmt.eprintfln("Failed to resolve content directory: %v", dir_err)
		os.exit(1)
	}
	defer delete(content_dir)

	if mk_err := os.make_directory_all(content_dir); mk_err != nil && mk_err != .Exist {
		fmt.eprintfln("Failed to create content directory: %v", mk_err)
		os.exit(1)
	}

	out_path, out_err := build_output_path(content_dir, shader_path, format)
	if out_err != nil {
		fmt.eprintfln("Failed to build shader output path: %v", out_err)
		os.exit(1)
	}
	defer delete(out_path)

	resolved_compiler, comp_ok := resolve_compiler(compiler, format)
	if !comp_ok {
		fmt.eprintfln("No compatible shader compiler found on PATH for %v (%v)", compiler, format)
		os.exit(1)
	}

	cache_dir, cache_dir_err := resolve_cache_dir()
	if cache_dir_err != nil {
		fmt.eprintfln("Failed to resolve cache directory: %v", cache_dir_err)
		os.exit(1)
	}
	defer delete(cache_dir)

	asset_hash, hash_err := compute_asset_hash(shader_path, out_path, stage, format, resolved_compiler)
	if hash_err != nil {
		fmt.eprintfln("Failed to hash shader asset: %v", hash_err)
		os.exit(1)
	}
	defer delete(asset_hash)

	if is_cached(cache_dir, asset_hash, out_path) {
		return
	}

	args := build_compiler_args(resolved_compiler, shader_path, out_path, format, stage)
	defer delete(args)

	if err := run_compiler(args[:]); err != nil {
		os.exit(1)
	}

	fmt.printfln("[Compiled]: %s", filepath.base(shader_path))

	if write_err := write_cache_entry(cache_dir, asset_hash); write_err != nil {
		fmt.eprintfln("Failed to write shader cache entry: %v", write_err)
		os.exit(1)
	}
}

@(private="package")
format_extension :: proc(format: Shader_Format) -> string {
	switch format {
	case .SPIRV:
		return ".spv"
	case .DXIL:
		return ".dxil"
	case .DXBC:
		return ".dxbc"
	case .MSL:
		return ".msl"
	}
	return ".spv"
}

@(private="package")
build_output_path :: proc(content_dir: string, shader_path: string, format: Shader_Format, allocator := context.allocator) -> (string, Error) {
	base := filepath.base(shader_path)
	stem := base
	for suffix in ([]string{".hlsl", ".glsl"}) {
		if strings.has_suffix(stem, suffix) {
			stem = stem[:len(stem) - len(suffix)]
			break
		}
	}

	out_name := fmt.aprintf("%s%s", stem, format_extension(format), allocator = allocator)
	defer delete(out_name, allocator)

	return filepath.join({content_dir, out_name}, allocator)
}

@(private="package")
compiler_executable_name :: proc(compiler: Shader_Compiler) -> string {
	switch compiler {
	case .Auto:
		return ""
	case .Shadercross:
		return "shadercross"
	case .Glslc:
		return "glslc"
	case .Glslang:
		return "glslangValidator"
	case .Dxc:
		return "dxc"
	}
	return ""
}

@(private="package")
resolve_compiler :: proc(preferred: Shader_Compiler, format: Shader_Format) -> (Shader_Compiler, bool) {
	if preferred != .Auto {
		exe := compiler_executable_name(preferred)
		if exe != "" && find_executable(exe) {
			return preferred, true
		}
		return preferred, false
	}

	if find_executable("shadercross") {
		return .Shadercross, true
	}

	switch format {
	case .SPIRV:
		if find_executable("glslc") do return .Glslc, true
		if find_executable("glslangValidator") do return .Glslang, true
		if find_executable("dxc") do return .Dxc, true
	case .DXIL:
		if find_executable("dxc") do return .Dxc, true
	case .DXBC, .MSL:
	}

	return .Auto, false
}

@(private="file")
find_executable :: proc(name: string) -> bool {
	path_env, found := os.lookup_env("PATH", context.allocator)
	if !found do return false
	defer delete(path_env)

	dirs, split_err := filepath.split_list(path_env, context.allocator)
	if split_err != nil do return false
	defer delete(dirs)

	exe_name := name
	when ODIN_OS == .Windows {
		exe_name = fmt.tprintf("%s.exe", name)
	}

	for dir in dirs {
		if dir == "" do continue
		candidate, join_err := filepath.join({dir, exe_name})
		if join_err != nil do continue
		exists := os.exists(candidate)
		delete(candidate)
		if exists do return true
	}
	return false
}

@(private="package")
build_compiler_args :: proc(
	compiler: Shader_Compiler,
	input_path: string,
	output_path: string,
	format: Shader_Format,
	stage: Shader_Stage,
) -> [dynamic]string {
	args := make([dynamic]string)

	switch compiler {
	case .Auto:
	case .Shadercross:
		append(&args, "shadercross", input_path, "-o", output_path)
		switch stage {
		case .Vertex:
			append(&args, "-t", "vertex")
		case .Fragment:
			append(&args, "-t", "fragment")
		case .Compute:
			append(&args, "-t", "compute")
		}
	case .Glslc:
		append(&args, "glslc")
		switch stage {
		case .Vertex:
			append(&args, "-fshader-stage=vertex")
		case .Fragment:
			append(&args, "-fshader-stage=fragment")
		case .Compute:
			append(&args, "-fshader-stage=compute")
		}
		append(&args, input_path, "-o", output_path)
	case .Glslang:
		append(&args, "glslangValidator", "-V")
		switch stage {
		case .Vertex:
			append(&args, "-S", "vert")
		case .Fragment:
			append(&args, "-S", "frag")
		case .Compute:
			append(&args, "-S", "comp")
		}
		append(&args, input_path, "-o", output_path)
	case .Dxc:
		append(&args, "dxc")
		switch stage {
		case .Vertex:
			append(&args, "-T", "vs_6_0")
		case .Fragment:
			append(&args, "-T", "ps_6_0")
		case .Compute:
			append(&args, "-T", "cs_6_0")
		}
		if format == .SPIRV {
			append(&args, "-spirv")
		}
		append(&args, "-Fo", output_path, input_path)
	}

	return args
}

@(private="file")
run_compiler :: proc(args: []string) -> Error {
	p, start_err := os.process_start({
		command = args,
		stdout  = os.stdout,
		stderr  = os.stderr,
	})
	if start_err != nil {
		fmt.eprintfln("Shader compiler failed to start: %s", start_err)
		return .Shader_Compilation_Failed
	}

	state, wait_err := os.process_wait(p)
	if wait_err != nil {
		fmt.eprintfln("Shader compiler wait failed: %s", wait_err)
		return .Shader_Compilation_Failed
	}

	if state.exit_code != 0 {
		fmt.eprintfln("Shader compilation failed with exit code: %d", state.exit_code)
		return .Shader_Compilation_Failed
	}

	return nil
}
