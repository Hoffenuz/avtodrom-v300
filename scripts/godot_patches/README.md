# Godot 4.7.2 patches

`godot-4.7.2-avtosmart.patch` holds every change made to Godot's source for the
engines built by `scripts/build.py --android-engine` and `--web-engine`.

| File | Change |
|---|---|
| `drivers/gles3/storage/render_scene_buffers_gles3.cpp` | MSAA over an internal buffer made a new framebuffer every frame and never freed it (godot#124258): phones ran out of memory |
| `drivers/gles3/shader_gles3.cpp` | Android and web: shader variants nothing binds are no longer compiled up front (faster first load) |
| `drivers/gles3/rasterizer_canvas_gles3.cpp` | Old Adreno drivers return NULL from `glMapBufferRange`: upload with `glBufferSubData` instead of crashing |
| `platform/android/detect.py` | Builds with NDK 28.2.13676358 (official: 29.0.14206865) |
| `SConstruct` | Android: the linker keeps the symbols; `build.py` strips the library and saves them for Play Console |

## Applying

Unpack `godot-4.7.2-stable.tar.xz` from Godot's GitHub release, then in its folder:

    git init
    git apply <avtodrom>/scripts/godot_patches/godot-4.7.2-avtosmart.patch

Point `GODOT_SRC` at that folder (default `C:/gsrc/godot-4.7.2-stable`) and run
`python scripts/build.py --android-engine`.

After changing the engine's source again, update the patch too.
