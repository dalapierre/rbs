# rbs

### Installation

1. Download the latest release zip from the [GitHub Releases](https://github.com/dalapierre/rbs/releases/latest) page.
2. Extract the archive.
3. Copy the `rbs` directory into the root of your project.

You can also clone this repository and copy `src` as `rbs` into your project if you prefer working from source.

---

RBS Stands for `Rune Build System`. It is a way to define build profiles for Odin projects and is an iteration over the [Rune](https://github.com/dalapierre/rune) CLI I previously built.

### Purpose

Having to write scripts or Makefiles to build projects can be annoying, especially if you need to support multiple architectures and OS. The goal of this project is to facilitate the development of a build system for Odin projects through custom CLI tools.

### How it works

The idea is that you create a simply odin file (usually called `rbs.odin`) that you place at the root of your project. From there, you can run the command `odin build . -out:rune.exe` (.exe if you are on windows). The result, is a build system that you can use by calling `./rune` from the root of your project.

#### Basic rbs.odin definition

With the `rbs` package in your project root, create a `rbs.odin` file and paste the following code:

```odin
package build

import "rbs"

main :: proc() {
    ctx := rbs.init_context()
    defer rbs.dispose_context(ctx)

    // define a profile, the first one is always the default
    rbs.add_profile(&ctx, "DEBUG", {
        entry = "src",          // path to the entry point of your package
        flags = "-vet -debug",  // some flags
        mode = .Executable,     // output type
        name = "wrath",         // name of your project
        output = "bin",         // output path
        arch = ODIN_ARCH,       // architecture of the profile, in this case, the current platform
        os = ODIN_OS            // os of the profile, in this case, the current os
    })

    // default command if you run ./rune
    rbs.add_command(&ctx, "", run)
    // run command if you run ./rune run
    rbs.add_command(&ctx, "run", run)
    // build command if you run ./rune build
    rbs.add_command(&ctx, "build", build)

    // process the build by looking at the arguments passed to the CLI
    rbs.process(ctx)
}

run :: proc(ctx: rbs.Context, p: rbs.Profile) { rbs.exec_cmd(ctx, .Run, p) }

build :: proc(ctx: rbs.Context, p: rbs.Profile) { rbs.exec_cmd(ctx, .Build, p) }
```

From there, you can build the file and should be able to call `./rune`, `./rune run` and `./rune build`.

#### How to extend

You can define a new profile by adding new profiles using `rbs.add_profile(...)`. You can specify which profile to use by adding the profile name after the command, e.g. `./rune run my_release_profile`

You can also have access to CLI flags and arguments by using the `rbs.get_cli(os.args)` command. This will return a list of args and flags with their values, this way you can specify custom rules such as:

```odin
import "core:fmt"
import "core:os"

// called through ./rune run -scn:some_scene
process_flags :: proc(ctx: ^rbs.Context) {
    cli := rbs.get_cli(os.args)
    defer rbs.dispose_cli(cli)

    if "scn" in cli.flags {
        p, ok := rbs.get_profile(ctx^, "DEBUG")
        if !ok do return
        f_room := fmt.aprintf("%s=%s", "-define:SCENE", cli.flags["scn"])
        p.flags = fmt.aprintf("%s %s", p.flags, f_room)
    }
}
```


### Other features

- Install depenencies such as dlls through `rbs.add_dependency(&ctx, "some_path")`
- Run scripts through `rbs.run_script("your script")`
- Add prebuild steps through `rbs.add_pre_build_step`
- Add post build steps through `rbs.add_post_build_step`

### Content Pipeline (`rcp`)

`rcp` (Rune Content Pipeline) is an optional subpackage under `rbs/rcp` for compiling assets such as shaders into your profile's output content directory (defaulting to `<output>/content`).

```odin
package build

import "rbs"
import "rbs/rcp"

main :: proc() {
    ctx := rbs.init_context()
    defer rbs.dispose_context(ctx)

    rbs.add_profile(&ctx, "DEBUG", {
        entry  = "src",
        flags  = "-vet -debug",
        mode   = .Executable,
        name   = "game",
        output = "bin",
        arch   = ODIN_ARCH,
        os     = ODIN_OS,
    })

    // Outputs compiled assets to bin/content (pass "" as 2nd arg to output directly to bin/)
    rbs.add_service(&ctx, rcp.init_pipeline("bin"))

    rbs.add_pre_build_step(&ctx, compile_shaders)
    rbs.add_command(&ctx, "build", build)

    rbs.process(ctx)
}

compile_shaders :: proc(ctx: rbs.Context, p: rbs.Profile) {
    pipeline, ok := rbs.get_service(ctx, rcp.Pipeline)
    if !ok do return

    rcp.compile_shader(pipeline, "shaders/triangle.vert.hlsl", .Vertex, .SPIRV)
    rcp.compile_shader(pipeline, "shaders/triangle.frag.hlsl", .Fragment, .SPIRV)
    // Optionally specify a compiler:
    // rcp.compile_shader(pipeline, "shaders/triangle.vert.glsl", .Vertex, .SPIRV, .Glslc)
}

build :: proc(ctx: rbs.Context, p: rbs.Profile) { rbs.exec_cmd(ctx, .Build, p) }
```

- **Formats**: `.SPIRV` (`.spv`), `.DXIL` (`.dxil`), `.DXBC` (`.dxbc`), `.MSL` (`.msl`).
- **Stages**: `.Vertex`, `.Fragment`, `.Compute`.
- **Compilers**: `.Auto` (default), `.Shadercross`, `.Glslc`, `.Glslang`, `.Dxc` (resolved from `PATH`).
- **Caching**: Source contents and build parameters are hashed into `.rcp-cache/` at the build root; unchanged assets whose output file still exists are skipped automatically.


