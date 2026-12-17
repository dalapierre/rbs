// Tests for rcp context, content dir resolution, and shader compilation.
package rcp

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import "core:time"

@(test)
test_init_pipeline_and_resolve_content_dir :: proc(t: ^testing.T) {
	ctx := init_pipeline("bin")
	testing.expect_value(t, ctx.output_dir, "bin")
	testing.expect_value(t, ctx.content_dir, "content")

	got, err := resolve_content_dir(ctx)
	defer delete(got)
	testing.expect_value(t, err, nil)
	exp1, _ := filepath.join({"bin", "content"}, context.temp_allocator)
	testing.expect(t, strings.has_suffix(got, exp1))

	custom := init_pipeline("bin", "assets")
	got_custom, err_custom := resolve_content_dir(custom)
	defer delete(got_custom)
	testing.expect_value(t, err_custom, nil)
	exp2, _ := filepath.join({"bin", "assets"}, context.temp_allocator)
	testing.expect(t, strings.has_suffix(got_custom, exp2))

	direct := init_pipeline("bin", "")
	got_direct, err_direct := resolve_content_dir(direct)
	defer delete(got_direct)
	testing.expect_value(t, err_direct, nil)
	testing.expect(t, strings.has_suffix(got_direct, "bin"))
}

@(test)
test_format_extension :: proc(t: ^testing.T) {
	testing.expect_value(t, format_extension(.SPIRV), ".spv")
	testing.expect_value(t, format_extension(.DXIL), ".dxil")
	testing.expect_value(t, format_extension(.DXBC), ".dxbc")
	testing.expect_value(t, format_extension(.MSL), ".msl")
}

@(test)
test_build_output_path :: proc(t: ^testing.T) {
	p1, err1 := build_output_path("bin/content", "shaders/triangle.vert.hlsl", .SPIRV)
	defer delete(p1)
	testing.expect_value(t, err1, nil)
	exp1, _ := filepath.join({"bin/content", "triangle.vert.spv"}, context.temp_allocator)
	testing.expect_value(t, p1, exp1)

	p2, err2 := build_output_path("bin/content", "shaders/quad.frag.glsl", .MSL)
	defer delete(p2)
	testing.expect_value(t, err2, nil)
	exp2, _ := filepath.join({"bin/content", "quad.frag.msl"}, context.temp_allocator)
	testing.expect_value(t, p2, exp2)

	p3, err3 := build_output_path("bin/content", "shaders/compute.comp", .DXIL)
	defer delete(p3)
	testing.expect_value(t, err3, nil)
	exp3, _ := filepath.join({"bin/content", "compute.comp.dxil"}, context.temp_allocator)
	testing.expect_value(t, p3, exp3)
}

@(test)
test_build_compiler_args_shadercross :: proc(t: ^testing.T) {
	args := build_compiler_args(.Shadercross, "shaders/tri.vert.hlsl", "bin/content/tri.vert.spv", .SPIRV, .Vertex)
	defer delete(args)

	testing.expect_value(t, len(args), 6)
	testing.expect_value(t, args[0], "shadercross")
	testing.expect_value(t, args[1], "shaders/tri.vert.hlsl")
	testing.expect_value(t, args[2], "-o")
	testing.expect_value(t, args[3], "bin/content/tri.vert.spv")
	testing.expect_value(t, args[4], "-t")
	testing.expect_value(t, args[5], "vertex")
}

@(test)
test_build_compiler_args_glslc :: proc(t: ^testing.T) {
	args := build_compiler_args(.Glslc, "shaders/tri.frag", "bin/content/tri.frag.spv", .SPIRV, .Fragment)
	defer delete(args)

	testing.expect_value(t, len(args), 5)
	testing.expect_value(t, args[0], "glslc")
	testing.expect_value(t, args[1], "-fshader-stage=fragment")
	testing.expect_value(t, args[2], "shaders/tri.frag")
	testing.expect_value(t, args[3], "-o")
	testing.expect_value(t, args[4], "bin/content/tri.frag.spv")
}

@(test)
test_build_compiler_args_dxc :: proc(t: ^testing.T) {
	args := build_compiler_args(.Dxc, "shaders/sim.comp.hlsl", "bin/content/sim.comp.spv", .SPIRV, .Compute)
	defer delete(args)

	testing.expect_value(t, len(args), 7)
	testing.expect_value(t, args[0], "dxc")
	testing.expect_value(t, args[1], "-T")
	testing.expect_value(t, args[2], "cs_6_0")
	testing.expect_value(t, args[3], "-spirv")
	testing.expect_value(t, args[4], "-Fo")
	testing.expect_value(t, args[5], "bin/content/sim.comp.spv")
	testing.expect_value(t, args[6], "shaders/sim.comp.hlsl")
}

@(test)
test_compile_shader_missing_source :: proc(t: ^testing.T) {
	p := init_pipeline("bin")
	err := compile_shader(p, "/nonexistent/shader.vert.hlsl", .Vertex, .SPIRV)
	testing.expect_value(t, err, RCP_Error.Shader_Source_Not_Found)
}

@(test)
test_asset_cache_hit_miss_and_invalidation :: proc(t: ^testing.T) {
	tmp := fmt.aprintf("/tmp/rcp_cache_test_%d", time.now()._nsec)
	defer delete(tmp)
	defer os.remove_all(tmp)

	os.make_directory_all(tmp)
	src_path, _ := filepath.join({tmp, "tri.vert.hlsl"}, context.temp_allocator)
	out_path, _ := filepath.join({tmp, "tri.vert.spv"}, context.temp_allocator)
	cache_dir, _ := filepath.join({tmp, ".rcp-cache"}, context.temp_allocator)

	testing.expect_value(t, os.write_entire_file(src_path, "void main() {}"), nil)

	h1, err1 := compute_asset_hash(src_path, out_path, .Vertex, .SPIRV)
	defer delete(h1)
	testing.expect_value(t, err1, nil)
	testing.expect(t, len(h1) == 64)

	// Neither cache file nor output exists
	testing.expect(t, !is_cached(cache_dir, h1, out_path))

	// Write cache entry without output file -> still not cached
	testing.expect_value(t, write_cache_entry(cache_dir, h1), nil)
	testing.expect(t, !is_cached(cache_dir, h1, out_path))

	// Create output file -> now cached
	testing.expect_value(t, os.write_entire_file(out_path, []u8{0x03, 0x02, 0x23, 0x07}), nil)
	testing.expect(t, is_cached(cache_dir, h1, out_path))

	// Different format produces different hash -> cache miss
	h_dxil, err_dxil := compute_asset_hash(src_path, out_path, .Vertex, .DXIL)
	defer delete(h_dxil)
	testing.expect_value(t, err_dxil, nil)
	testing.expect(t, h1 != h_dxil)
	testing.expect(t, !is_cached(cache_dir, h_dxil, out_path))

	// Different compiler produces different hash -> cache miss
	h_glslc, err_glslc := compute_asset_hash(src_path, out_path, .Vertex, .SPIRV, .Glslc)
	defer delete(h_glslc)
	testing.expect_value(t, err_glslc, nil)
	testing.expect(t, h1 != h_glslc)

	// Modified source content produces different hash -> cache miss
	testing.expect_value(t, os.write_entire_file(src_path, "void main() { int x = 1; }"), nil)
	h2, err2 := compute_asset_hash(src_path, out_path, .Vertex, .SPIRV)
	defer delete(h2)
	testing.expect_value(t, err2, nil)
	testing.expect(t, h1 != h2)
	testing.expect(t, !is_cached(cache_dir, h2, out_path))
}
