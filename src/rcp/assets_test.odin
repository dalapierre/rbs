// Tests for rcp asset copying and caching.
package rcp

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:testing"
import "core:time"

@(test)
test_copy_asset_and_cache :: proc(t: ^testing.T) {
	tmp := fmt.aprintf("/tmp/rcp_copy_test_%d", time.now()._nsec)
	defer delete(tmp)
	defer os.remove_all(tmp)

	os.make_directory_all(tmp)
	src_dir, _ := filepath.join({tmp, "assets"}, context.temp_allocator)
	os.make_directory_all(src_dir)

	src_path, _ := filepath.join({src_dir, "config.json"}, context.temp_allocator)
	testing.expect_value(t, os.write_entire_file(src_path, `{"v":1}`), nil)

	p := init_pipeline(tmp, "content")
	out_path, _ := filepath.join({tmp, "content", "config.json"}, context.temp_allocator)

	cache_dir, cache_dir_err := resolve_cache_dir()
	testing.expect_value(t, cache_dir_err, nil)
	defer delete(cache_dir)

	// Clean up cache entries created by this test
	h1, h1_err := compute_copy_hash(src_path, out_path)
	testing.expect_value(t, h1_err, nil)
	defer delete(h1)
	defer {
		cf, _ := filepath.join({cache_dir, h1}, context.temp_allocator)
		os.remove(cf)
	}

	// First copy: copies file and populates cache
	copied1, err1 := copy_asset_impl(p, src_path)
	testing.expect_value(t, err1, nil)
	testing.expect(t, copied1)
	testing.expect(t, os.exists(out_path))

	data1, read_err1 := os.read_entire_file(out_path, context.allocator)
	testing.expect_value(t, read_err1, nil)
	defer delete(data1)
	testing.expect_value(t, string(data1), `{"v":1}`)

	// Second copy without changes: cache hit, skipped
	copied2, err2 := copy_asset_impl(p, src_path)
	testing.expect_value(t, err2, nil)
	testing.expect(t, !copied2)

	// Delete output file -> cache miss, re-copied
	testing.expect_value(t, os.remove(out_path), nil)
	copied3, err3 := copy_asset_impl(p, src_path)
	testing.expect_value(t, err3, nil)
	testing.expect(t, copied3)
	testing.expect(t, os.exists(out_path))

	// Modify source file -> cache miss, overwritten with new content
	testing.expect_value(t, os.write_entire_file(src_path, `{"v":2}`), nil)
	h2, h2_err := compute_copy_hash(src_path, out_path)
	testing.expect_value(t, h2_err, nil)
	defer delete(h2)
	defer {
		cf2, _ := filepath.join({cache_dir, h2}, context.temp_allocator)
		os.remove(cf2)
	}

	copied4, err4 := copy_asset_impl(p, src_path)
	testing.expect_value(t, err4, nil)
	testing.expect(t, copied4)

	data2, read_err2 := os.read_entire_file(out_path, context.allocator)
	testing.expect_value(t, read_err2, nil)
	defer delete(data2)
	testing.expect_value(t, string(data2), `{"v":2}`)
}

@(test)
test_copy_asset_errors :: proc(t: ^testing.T) {
	tmp := fmt.aprintf("/tmp/rcp_copy_err_test_%d", time.now()._nsec)
	defer delete(tmp)
	defer os.remove_all(tmp)
	os.make_directory_all(tmp)

	p := init_pipeline(tmp, "content")

	// Empty path
	copied_empty, err_empty := copy_asset_impl(p, "")
	testing.expect(t, !copied_empty)
	testing.expect_value(t, err_empty, RCP_Error.Asset_Source_Not_Found)

	// Non-existent path
	copied_missing, err_missing := copy_asset_impl(p, "/tmp/does_not_exist_rcp_asset.png")
	testing.expect(t, !copied_missing)
	testing.expect_value(t, err_missing, RCP_Error.Asset_Source_Not_Found)
}

@(test)
test_copy_asset_with_subdir :: proc(t: ^testing.T) {
	tmp := fmt.aprintf("/tmp/rcp_copy_subdir_test_%d", time.now()._nsec)
	defer delete(tmp)
	defer os.remove_all(tmp)

	os.make_directory_all(tmp)
	src_path, _ := filepath.join({tmp, "hero.png"}, context.temp_allocator)
	testing.expect_value(t, os.write_entire_file(src_path, "PNGDATA"), nil)

	p := init_pipeline(tmp, "content")

	cache_dir, cache_dir_err := resolve_cache_dir()
	testing.expect_value(t, cache_dir_err, nil)
	defer delete(cache_dir)

	sprites_out, _ := filepath.join({tmp, "content", "sprites", "hero.png"}, context.temp_allocator)
	ui_out, _ := filepath.join({tmp, "content", "textures", "ui", "hero.png"}, context.temp_allocator)

	h_sprites, _ := compute_copy_hash(src_path, sprites_out)
	defer delete(h_sprites)
	defer {
		cf, _ := filepath.join({cache_dir, h_sprites}, context.temp_allocator)
		os.remove(cf)
	}

	h_ui, _ := compute_copy_hash(src_path, ui_out)
	defer delete(h_ui)
	defer {
		cf, _ := filepath.join({cache_dir, h_ui}, context.temp_allocator)
		os.remove(cf)
	}

	// Copy with trailing slash subdir
	copied1, err1 := copy_asset_impl(p, src_path, "sprites/")
	testing.expect_value(t, err1, nil)
	testing.expect(t, copied1)
	testing.expect(t, os.exists(sprites_out))

	// Same subdir without trailing slash -> cache hit
	copied2, err2 := copy_asset_impl(p, src_path, "sprites")
	testing.expect_value(t, err2, nil)
	testing.expect(t, !copied2)

	// Different nested subdir -> cache miss, copies to new subdir
	copied3, err3 := copy_asset_impl(p, src_path, "textures/ui")
	testing.expect_value(t, err3, nil)
	testing.expect(t, copied3)
	testing.expect(t, os.exists(ui_out))
}

@(test)
test_copy_asset_directory :: proc(t: ^testing.T) {
	tmp := fmt.aprintf("/tmp/rcp_copy_dir_test_%d", time.now()._nsec)
	defer delete(tmp)
	defer os.remove_all(tmp)

	sprites_dir, _ := filepath.join({tmp, "src", "sprites"}, context.temp_allocator)
	nested_dir, _ := filepath.join({sprites_dir, "ui"}, context.temp_allocator)
	os.make_directory_all(nested_dir)

	hero_src, _ := filepath.join({sprites_dir, "hero.png"}, context.temp_allocator)
	btn_src, _ := filepath.join({nested_dir, "btn.png"}, context.temp_allocator)
	testing.expect_value(t, os.write_entire_file(hero_src, "HERO_V1"), nil)
	testing.expect_value(t, os.write_entire_file(btn_src, "BTN_V1"), nil)

	out_root, _ := filepath.join({tmp, "out"}, context.temp_allocator)
	p := init_pipeline(out_root, "content")

	cache_dir, cache_dir_err := resolve_cache_dir()
	testing.expect_value(t, cache_dir_err, nil)
	defer delete(cache_dir)

	hero_out, _ := filepath.join({out_root, "content", "sprites", "hero.png"}, context.temp_allocator)
	btn_out, _ := filepath.join({out_root, "content", "sprites", "ui", "btn.png"}, context.temp_allocator)
	hero_data_out, _ := filepath.join({out_root, "content", "data", "sprites", "hero.png"}, context.temp_allocator)
	btn_data_out, _ := filepath.join({out_root, "content", "data", "sprites", "ui", "btn.png"}, context.temp_allocator)

	cleanup_hash :: proc(cache_dir, src, dst: string) {
		h, err := compute_copy_hash(src, dst)
		if err == nil {
			cf, _ := filepath.join({cache_dir, h}, context.temp_allocator)
			os.remove(cf)
			delete(h)
		}
	}
	defer {
		cleanup_hash(cache_dir, hero_src, hero_out)
		cleanup_hash(cache_dir, btn_src, btn_out)
		cleanup_hash(cache_dir, hero_src, hero_data_out)
		cleanup_hash(cache_dir, btn_src, btn_data_out)
	}

	// Copy directory to content/sprites/*
	copied1, err1 := copy_asset_impl(p, sprites_dir)
	testing.expect_value(t, err1, nil)
	testing.expect(t, copied1)
	testing.expect(t, os.exists(hero_out))
	testing.expect(t, os.exists(btn_out))

	// Re-copy with trailing slash -> cache hit
	sprites_slash := fmt.tprintf("%s/", sprites_dir)
	copied2, err2 := copy_asset_impl(p, sprites_slash)
	testing.expect_value(t, err2, nil)
	testing.expect(t, !copied2)

	// Modify one file -> cache miss, updates output
	testing.expect_value(t, os.write_entire_file(hero_src, "HERO_V2"), nil)
	defer cleanup_hash(cache_dir, hero_src, hero_out)
	copied3, err3 := copy_asset_impl(p, sprites_dir)
	testing.expect_value(t, err3, nil)
	testing.expect(t, copied3)

	hero_bytes, read_err := os.read_entire_file(hero_out, context.allocator)
	testing.expect_value(t, read_err, nil)
	defer delete(hero_bytes)
	testing.expect_value(t, string(hero_bytes), "HERO_V2")

	// Copy directory into subdir "data" -> content/data/sprites/*
	copied4, err4 := copy_asset_impl(p, sprites_dir, "data")
	testing.expect_value(t, err4, nil)
	testing.expect(t, copied4)
	testing.expect(t, os.exists(hero_data_out))
	testing.expect(t, os.exists(btn_data_out))
}
