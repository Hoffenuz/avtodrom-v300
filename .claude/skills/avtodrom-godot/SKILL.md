---
name: avtodrom-godot
description: AvtoSmart Avtodrom (Godot 4.7.2 + C++ GDExtension haydovchilik imtihoni simulyatori) loyihasida ishlash tartibi — build/test buyruqlari, debug bayroqlari, skrinshot olish, Blender pipeline, Android AAB/APK, ma'lum tuzoqlar. Shu repozitoriyda istalgan vazifa (xato tuzatish, grafika, mashina qo'shish, build, Play Store) boshlanganda ishlating.
---

# AvtoSmart Avtodrom — ish tartibi

Har qadamdan oldin: kerakli faylni `Grep` bilan toping, `Read` ni `offset/limit` bilan o'qing
(`token-limit-discipline` skilli). Bu yerdagi buyruqlarni qayta "kashf qilmang".

## Tuzilma (qisqa)
- `native/src/sim` — fizika (C++, Godot'siz), `native/src/godot` — `AvtoVehicle` (RigidBody3D).
- `game/src/exam` — `ExamDirector` + `ex_*.gd` mashqlar; `game/src/game/drive.gd` — haydash sahnasi;
  `autopilot.gd` — "Namuna" va e2e test; `traffic_cars.gd` — boshqa qatnashchilar.
- `game/src/course/surroundings.gd` — bino, daraxt, shahar (har yuklashda qayta quriladi).
- `pipeline/course_def.py` — avtodrom geometriyasi → `game/data/course.json`;
  `--truck` → `course_truck.json` (Gazelle, BC toifa marshruti). O'zgartirgach bake qiling.
  Yengil/yuk farqi (sxema bo'yicha): 90° — yuk 1-yo'lak, yengil 2-; zmeyka — yengil B (sharqiy, 1-),
  yuk A (g'arbiy, keng); quti — yuk P1; parallel — yengil cho'ntaklar (7.6.1+7.4.3), yuk finish
  orolidagi uzun cho'ntak (7.6.1+7.4.1, TRUCK_POCKET_PX). `--debug` ikkala rejimda overlay chizadi
  (`reference/debug_course[_truck].png`). Belgi rasmi o'zgarsa: `python pipeline/make_sign_atlas.py` + import.
- Mashinalar: `car.gd` `MODELS` + C++ preset (`vehicle_params.cpp`). Yuk: `CourseData.TRUCKS`.
  Onix: menyuda bitta "onix", `Session.car_id()` sozlama `onix_gearbox` bo'yicha `onix`/`onix_at` beradi
  (bitta model, `Car.spec_for()`; `configure()` model yo'li bir xil bo'lsa qayta yuklamaydi).
- Autopilot tepalikda: to'xtaydi, qo'l tormozi, gaz, keyin qo'l tormozi tushadi (`_hill_t`; boshlangan chiqish
  oxirigacha boradi — aks holda 60 s sekin sudralardi).
- Rang: `vehicle/car_paint.gd` (6 rang: oq, to'q kulrang, Darkmoon Blue, qora, to'q qizil, shampan, `paint_<car>` sozlamalari, Gazelle yo'q). Faqat bo'yoq materiali
  (`Car._paint`, `refresh_paint()`) — grafikaga yuk yo'q. Menyu: mashina ostidagi "Rang va uzatma" oynasi
  (`--menu-page=car_options`), `Settings.changed` → turntable mashinasi yangilanadi.

## Buyruqlar (repo ildizidan, Git Bash)
```
G=tools/godot/Godot_v4.7.2-stable_win64_console.exe
py scripts/run_tests.py --quick              # C++ 63 + Jolt 20 (~1 daq). `python` 3.11 da SCons yo'q → `py` (3.14)
python scripts/run_tests.py                  # to'liq: 4 mashina e2e, xato aniqlash, 60 namuna (~50 daq, fonda!)
(cd game && ../$G --headless --path . --import)                       # yangi class_name / asset'dan keyin
(cd game && ../$G --headless --path . --script res://tests/bake_course.gd)  # course.json o'zgarsa
python pipeline/course_def.py [--debug] ; python pipeline/course_def.py --truck
python pipeline/i18n_source.py               # matnlar (3 til) -> game/data/i18n.json
python scripts/build.py --installer          # bake + Windows EXE + Inno Setup o'rnatuvchi
python scripts/build.py --android            # APK + debug APK + AAB (imzolangan)
py scripts/build.py --web [--no-native]      # wasm (emsdk C:/emsdk, 4.0.11) + export/web (threadsiz, dlink)
py scripts/build.py --web-engine             # qisqartirilgan web dvigatel (C:/gsrc/godot-4.7.2-stable, GODOT_SRC) → tools/web_template; --web uni avtomatik ishlatadi
py scripts/build.py --publish-web            # github.com/avtodrom/avtodrom-web ga bitta commit (force); Cloudflare Workers Builds joylaydi
py -m http.server 8060 --directory export/web   # lokal sinov (eksportdan OLDIN serverni to'xtating — papka band bo'ladi)
(cd native && python -m SCons -j12 target=template_release)  # C++ o'zgarsa; Android: platform=android arch=arm64 ndk_version=28.2.13676358
```
Bitta mashq/imtihon tekshiruvi (headless, tez):
`(cd game && ../$G --headless --path . res://scenes/drive.tscn --fixed-fps 120 -- --autopilot-test --quit-after-s=600 --car=gazelle --mode=practice --exercise=box --demo) | grep -E "^RESULT|^PENALTY"`
Kutilgan natija: `RESULT ... penalty=0` va `EXIT 0`. `--headless` (dummy renderer) menyu/haydash sahnasidan
keyin engine o'chayotganda segfault (139) beradi — haqiqiy renderer (oyna) va eksport toza chiqadi; shuning
uchun `run_tests.py` exit kodini emas, `EXIT <kod>` qatorini o'qiydi.

## Debug bayroqlari (`--` dan keyin)
`--mode=exam|practice|free --exercise=<id> --demo --car=nexia2|cobalt_at|gentra|gazelle --camera=cockpit|chase|top
--autopilot --seed=N --traffic=N --traffic-near --traffic-log --quality=0..2 --set=key:value --perf
--shots=<dir> --shot-every=S --quit-after-s=S --menu-page=... --settings-tab=... --start=exam|free|<id>
--stall-test --print-diagnostics --physics-hz=60 --no-process=<node,...> --keys-sheet (F1 oynasi ochiq) --hang-test
--prompt-test=rate|update (menyudagi yulduzcha / yangilanish oynasi) --faults=<...> (xato sxemalari, autopilot.gd)`
- `--set=key:value` qiymatni `str_to_var` bilan o'qiydi: matn qo'shtirnoqda bo'lsin (`"--set=paint_onix:\"red\""`).
- Eksport EXE sahna yo'lini qabul qilmaydi → `--start=` bilan menyudan kiring.
- Skrinshot: `--windowed --resolution 1920x1080` (aks holda to'liq ekran va fokusni oladi).
- Statik ko'rinishlar: `res://tests/scenery_shots.tscn -- <dir> <quality> <shots.json>`;
  mashina yaqindan: `res://tests/car_render_test.tscn -- <dir> <car> [detail|detail_lit|spin|brake|turn]`
  (`turn` — chap burilish chiroqlari yonib turadi; kabina suratlarida `set_interior_audio(true)`).

## Tuzoqlar (har safar tekshiring)
- Bake (`tests/bake_course.gd`) `--script` rejimida ishlaydi — autoload'lar (`Loading`, `Settings`, `Session`,
  `Loc`) yo'q. `course/`, `vehicle/car.gd` va ular yuklaydigan skriptlarda autoload'ni NOM bilan chaqirmang
  (kompilyatsiya xatosi → bake abadiy kutadi). Daraxt orqali: `(Engine.get_main_loop() as SceneTree).root.get_node_or_null("Loading")`.
- Cursor'dagi godot-tools LSP (`--lsp-port`) DLL'ni band qiladi → import/bake/export oldidan o'ldiring.
- Foydalanuvchi `export/windows/Avtodrom.exe` ni ochib qo'yishi mumkin → eksport `.tmp` bo'lib qoladi.
- Bu tarmoqda katta HTTPS yuklamalar vaqti-vaqti bilan buziladi (`SEC_E_DECRYPT_FAILURE`): `curl -C -` bilan qayta urining;
  Gradle `tools/gradle/` dan. Sabab (2026-10-09 tashxis): internet telefon hotspot'i ("poco x6") + arzon USB Wi-Fi
  (Ralink/MediaTek MT7601U, VID_148F&PID_7601, 2.4 GHz, Windows'ning 2007-yilgi umumiy drayveri) — drayver
  aloqani o'zi uzadi ("disconnected by the driver", 2 kunda 16 marta, NDIS reset), uTorrent ko'p ulanish ochadi
  (Tcpip 4231 port tugashi). Tizim sozlamalarini o'zgartirmang — foydalanuvchiga yo'l-yo'riq bering.
- AAB eksporti birinchi urinishda Maven xatosi bilan yiqilishi mumkin — qayta ishga tushiring.
- AAB yozilgandan keyin Godot jarayoni yopilmay qolsa — Gradle demoni oqimni ushlagan:
  `game/android/build/gradle.properties` da `org.gradle.daemon=false` bo'lishi kerak (shablon qayta
  o'rnatilsa yana qo'shing). Fon build'lari tugaganini fayl vaqtidan ham tekshiring.
- Heredoc ichida apostrof (`'`) bo'lgan uzun Python tahrirlar Bash'da buziladi → skriptni fayl qilib yozing.
- Blender: `"/c/Program Files/Blender Foundation/Blender 5.1/blender.exe" -b --python <script> -- ...`;
  skriptni `inspect.py` deb nomlamang (std modulni yopadi).
- Sozlamalar foydalanuvchiniki: `%APPDATA%/Godot/app_userdata/Avtodrom/settings.cfg` — testda `--set` saqlab
  qo'yishi mumkin, oldin nusxa oling.
- Versiya 3 joyda: `project.godot config/version`, `export_presets.cfg` (2 ta Android preset: code+name,
  Windows file/product_version). Play'ga har yuklashda versionCode +1.

## Yuklash muammosi (loading'da qotish)
- Butun dastur qotsa (GPU drayveri pipeline yaratishda osiladi) hech qanday kod ishlamaydi. Shuning uchun
  "himoya belgisi": `Loading.guard_begin/guard_end` → `user://hang_guard.cfg`; keyingi ishga tushishda
  belgi qolgan bo'lsa → `user://graphics_override.cfg` (OpenGL) + past sifat + menyuda ogohlantirish.
  Faqat release build'da (`--guard-test` bilan editor'da ham). `--no-restart` — avtomatik qayta ishga tushmasin.
- Tasdiqlangan sabab: AMD integrated GPU Vulkan'da osiladi, OpenGL'da ishlaydi. 1.0.4 dan: Android standart
  OpenGL; desktop integrated GPU birinchi ishga tushishda OpenGL'ga o'tadi (`renderer_checked`); watchdog oqimi
  guard paytida 20 s kadr bo'lmasa OpenGL yozib darhol qayta ishga tushiradi (`relaunch_now`). Sinov:
  `--guard-test --start=free --hang-test` (Vulkan'da 120 s osiladi → 20 s da OpenGL'da qayta ochiladi).
  Qayta ochilgan jarayon alohida — natijani `logs/godot.log` dan o'qing; testdan keyin override va settings'ni tiklang.
- Renderer'ni almashtirish: `project.godot` → `config/project_settings_override="user://graphics_override.cfg"`;
  Sozlamalar → Grafika → "OpenGL (moslik) rejimi". Testlardan keyin bu faylni o'chiring.
- `Loading.stage("<nom>")` har bosqichni jurnalga yozadi (`LOAD step ...`). 30 s ichida tugamasa
  ekranda "Yuklash to'xtab qoldi" + "Jurnalni nusxalash". Sozlamalar → Ilova haqida → "Jurnalni nusxalash"
  qurilma/GPU/sozlama + oxirgi 2 jurnalni beradi. Foydalanuvchidan shu matnni so'rang.
- Sifat: `Settings.detect_quality()` GPU turiga qarab; `drive.gd _watch_frame_rate` FPS < 22 bo'lsa
  avtomatik pasaytiradi (`quality_user` true bo'lsa yo'q).

## Web (brauzer) versiyasi
- Renderer faqat WebGL2 = gl_compatibility, telefon bilan bir xil yo'l. `OS.has_feature("web")`; Android brauzer `web_android` → `Settings.is_mobile()` true.
- **Qisqartirilgan web dvigatel (2026-10-26):** `scripts/web_engine_profile.py` (SCons profili: ~45 modul o'chiq, 2D fizika/navigatsiya/XR yo'q, text_server_fb) + `build.py --web-engine` (platform/target/threads/dlink/optimize=size/lto=full buyruq qatorida — profil faylidan `target` o'qilmaydi). `index.side.wasm` 44.1 → 31.5 MB (gz 10.5 → 7.4). `export_web` `tools/web_template/web_dlink_nothreads_release.zip` bo'lsa preset "Web" ning `custom_template/release` ini vaqtincha unga qo'yadi (fayl baytlari bilan tiklanadi — CRLF saqlanadi). Tuzoqlar: `deprecated=no` bo'lmaydi (godot-cpp `get_godot_version`, skriptlarda `Image.create()`); `vhacd` kerak (car.gd `create_convex_shape(true, true)`); svg kerak (standart tema ikonkalari); OptionButton/PopupMenu ishlatilgani uchun `disable_advanced_gui` bo'lmaydi. Dvigatel emsdk 4.0.11 bilan (rasmiy shablon 4.0.20 edi). Muvaffaqiyatsiz yuklanish profilda "safe graphics" belgisini qoldiradi — perf sinovini toza profil bilan qiling.
- Godot web shablonlari: `%APPDATA%/Godot/export_templates/4.7.2.stable/web_dlink_nothreads_*.zip` (tpz dan ochilgan). Preset "Web": extensions_support=true, thread_support=false (COOP/COEP kerak emas).
- **Ovoz (2026-10-23):** threadsiz webda Godot mikseri asosiy oqimda — har sekin kadr ovozda uzilish edi. Dvigatel ovozi endi `WebEngineSound` (GDScript) → shell.html `window.avtodromEngine` AudioWorklet (EngineSound C++ sintezining JS nusxasi, brauzer audio oqimida); boshqa ovozlar `default_playback_type.web=1` (Sample, brauzerning o'zi). Worklet yo'q bo'lsa eski EngineSound `playback_type=STREAM` bilan. EngineSound sintezini o'zgartirsangiz shell.html dagi `PROC` ni ham o'zgartiring.
- project.godot web overridelari: `audio/general/default_playback_type.web=1` (Sample), `window/size/mode.web=0`, `limits/opengl/max_*lights*.web=2` (omni/spot yo'q; D3D kompilyatsiyasi ~20% tezroq).
- Webda yashirilgan: OpenGL tanlovi, to'liq ekran, "Chiqish". Fizika 60 Hz (telefondek).
- **Shader warmup** (`ShaderWarmup`, faqat gl_compatibility: web, Android, desktop OpenGL): yuklash paytida `root.disable_3d`, `Loading.finish()` da har bir noyob material kamera oldidagi kvadratda kadrma-kadr chiziladi (cull_mask 1<<19). Avval birinchi kadr 27 s qotardi (Chrome "sahifa javob bermayapti"). Keshdan ~25 ms/qadam. **Muhim (2026-10-18):** kamera `cull_mask` va ko'zgular 3D yoqilishidan OLDIN cheklanadi — aks holda birinchi kadr butun sahnani chizib hamma shaderni bitta kadrda kompilyatsiya qilardi (native ANGLE sovuq 52 s bitta kadr, brauzer 9.4 s). Kvadratlardan keyin sahna qismlari (`_parts`: skriptsiz katta guruhlar 2 pog'ona ochiladi, skriptli tugunlar butun) kadrma-kadr ko'rsatiladi — soya xaritasi va boshqa variantlar ham bo'linadi. Brauzerdagi eng uzun kadr 9.4 → 2.7 s. `WARM step/part` qatorlari 250 ms dan sekin qadamlarni jurnalga yozadi. `--quit-after-s` warm paytida tugasa native exit crash bo'lishi mumkin (sinovda taymersiz ishlating).
- `shading/overrides/force_vertex_shading.web=true`: ANGLE D3D11 kompilyatsiyasi ~4x tez (sovuq: menyu 3.7 s, haydash 6.9 s; oldin 16.5 + 34). Faqat quyosh bor — ko'rinish deyarli bir xil.
- To'liq ekran / telefon: preset `html/head_include` JS — birinchi bosish/tugmada requestFullscreen (+ telefonda landscape lock, desktopda Escape keyboard.lock), tik holatda `#rotate-hint`. PWA yoqilgan (display fullscreen, landscape, ikonkalar).
- Sovuq kirishni natively takrorlash: shader_cache'ni o'chirib `--rendering-driver opengl3_angle` (ANGLE D3D11, brauzer bilan bir xil vaqtlar).
- Shell: `game/web/shell.html` (MB progress — sizes `package_web` tomonidan `__AVTODROM_SIZES__` o'rniga yoziladi; ilova havolalari `window.AVTODROM` + `WebLinks`; telefon DPR 1.5 ga cheklangan — Emscripten `blitOffscreenFramebuffer` getParameter stall'i 2.6x da kadrning 67% edi).
- **Ikki pck**: `index.pck` (preset "Web", faqat S3TC) va `index.mobile.pck` (preset "Web Mobile", `--export-pack`, faqat ETC2). Godot webda ETC2 ni doim "bor" deb oladi va S3TC ni afzal ko'radi → shell `WEBGL_compressed_texture_s3tc` bo'lsa index.pck, aks holda mobile (`GODOT_CONFIG.mainPack`). Ikkalasi birga 54 MB edi, endi har biri ~37 MB. Desktop'da mobile pck → `compressedTexImage2D: invalid format` (kutilgan).
- **Kesh (1.0.15)**: shell fetch o'rami pck/wasm ni bitta Cache API keshida (`avtodrom-files`) **fayl mazmuni xeshi** bo'yicha saqlaydi (`<url>?v=<sha256[:16]>`, xesh `package_web` → `__AVTODROM_SIZES__` [raw, gz, hash]); Worker ETag ham fayl xeshi. Reliz faqat o'zgargan faylni yuklatadi (odatda pck; 44 MB dvigatel emas). Eski kalitlar va `avtodrom-<build>` keshlari o'chiriladi, `navigator.storage.persist()`. Ikkinchi kirishda tarmoqdan 0 bayt (scratchpad `mkcache.py` + `webtest/cache.js` bilan tekshirilgan).
- **Telefon pck kichikroq teksturalar bilan**: `build.py` `MOBILE_SMALL` (yer normal/arm 512, belgi atlasi 1024) nusxalarini `game/_mobile_tex/` da import qiladi (gitignore, barcha preset exclude) va `patch_pack()` `index.mobile.pck` ichidagi asl ETC2 fayl mazmunini almashtiradi (36.6 → 28.3 MB). Desktop Chrome'da ETC2 pck ni sinab bo'lmaydi (`WEBGL_compressed_texture_etc` yo'q → qora belgilar, patchsiz ham) — butunlikni md5 bilan tekshiring.
- **Service worker**: Godot Engine o'zi `installServiceWorker()` qilardi (index.html ni ham keshdan berib, yangilanish bir tashrif kechikardi). Endi `GODOT_CONFIG.serviceWorker=''` + eski registratsiyalar unregister; `index.service.worker.js` o'rniga `game/web/service_worker.js` (eski SW bor brauzerlarda keshni o'chirib, o'zini unregister qiladi).
- WebGL context lost / wasm abort (OOM) → `#stopped` overlay + "Qayta yuklash" (Godot'ning inglizcha alert'i o'rniga).
- Ekran tugmalari webda kompyuterda ham sukut bo'yicha yoqiq (foydalanuvchi talabi).
- Android brauzer: APK havolasi yo'q — "Tez orada Google Play'da" (shell karta + menyu "Ilova" oynasi, `WebLinks.app_soon()`); Windows'da installer havolasi qoladi.
- SEO (avtodrom.avtotestu.uz): shell head'da title/description/canonical/OG/Twitter/JSON-LD (WebApplication), yuklanish ekranida h1 + matn, noscript. `deploy/web/` (robots.txt, sitemap.xml `__LASTMOD__`, og.jpg 1200x630, Google tasdiq fayli) `export_web` da export/web ga ko'chiriladi (game/ ichiga qo'ymang — Godot import qilib pck ga qo'shadi). Asosiy saytdagi /avtodrom "jarima ballari" uchun; bu subdomen "avtodrom simulyatori" so'rovlari uchun.
- `--no-hud`: HUD'siz kadr (og.jpg: `--camera=chase --no-hud --shots=`).
- Playwright persistent profil qisqa yo'lda (`VOSSTE~1`) Cache API `UnknownError` beradi — `chromium.launch()+newContext` ishlating.
- Webda `Engine.max_fps` qo'ymang (60 cap rAF bilan 30 FPS beradi) — `Settings.frame_limit()` webda 0. `--perf` da menyu ham cap qo'ymaydi; URL `?args=--perf` argument uzatadi.
- Qurilma darajasi (WEB_DETECT=2, o'zgarsa eski avto-darajalar qayta aniqlanadi): `deviceMemory` 2 ning darajasiga pastga yaxlitlanadi (6 GB → 4) — zaif faqat ≤2; kuchli GPU (Adreno 640+, Mali G76-78/G610+, Immortalis, Xclipse, Apple) → 1, eng yangilari + 8 GB → 2. Webda `environment_setup` `Settings.is_mobile()` ishlatadi (`OS.has_feature("mobile")` web_android'da false!). FPS kuzatuvchisi median kadr bo'yicha (bir martalik qotish grafikani pasaytirmaydi).
- Qurilma darajasi: `Settings._detect_web_quality()` (WebGL UNMASKED_RENDERER, deviceMemory, cores) → zaif telefon `lite_scenery` (City/ParkedCar/props yashirin, daraxt 1/4).
- Lokal Worker: `export/web-cf` da `npx wrangler@4 dev --port 8787`. TaskStop npx bolalarini o'ldirmaydi — `wrangler` node jarayonlari + `taskkill /F /IM workerd.exe`.
- Headless sinov: Playwright (scratchpad/webtest/run.js, `channel:'chrome'`, `--use-angle=d3d11`, persistent profile). `--use-angle=gl` NVIDIA drayver keshi tufayli sovuq kompilyatsiyani yashiradi.

## Telefon brauzerida qotish (2026-11-05 tashxis va tuzatishlar)
- O'lchov usuli: telefon Chrome'ini `adb forward tcp:9222 localabstract:chrome_devtools_remote` bilan ochib,
  Playwright `connectOverCDP` orqali konsolni o'qish (scratchpad `webtest/phone_console.js`, `phone_ab.js`,
  `phone_glspy3.js` — WebGL `linkProgram`/`getProgramParameter` o'ramlari har dasturni vaqti va
  MaterialUniforms nomlari bilan yozadi). URL `?args=--perf --start=exam --autopilot --quit-after-s=75`.
- Topilma: haydash o'zi 60 fps (Adreno 710, p99 17 ms, sifat 0/1/2 farqi yo'q). "Qotish" = shader kompilyatsiyasi:
  Chrome Android (ANGLE GLES, Adreno) **dastur keshini saqlamaydi** — har kirishda, hatto bitta sessiyada qayta
  yuklaganda ham, hammasi qayta kompilyatsiya bo'ladi (material ~0.45 s, 25 material → 13–17 s yuklash).
- Sabab 1 (dvigatel): `ShaderGLES3::_initialize_version` har material uchun 4 variantni (color, color+instancing,
  depth, depth+instancing) standart spetsializatsiya bilan kompilyatsiya qilardi — ularning birortasi sahnada
  bog'lanmaydi (haqiqiy spetsializatsiya keyin alohida kompilyatsiya bo'ladi). Material uchun 6 dastur / ~480 ms,
  shundan ~350 ms bekor. Yamoq: `C:/gsrc/godot-4.7.2-stable/drivers/gles3/shader_gles3.cpp` (`#ifndef WEB_ENABLED`
  atrofida, asl nusxa `shader_gles3.cpp.orig`) → `py scripts/build.py --web-engine`. Linker (lto=full) 6–8 GB
  xotira so'raydi: `LLVM ERROR: out of memory` bo'lsa Gradle demoni (`gradlew --stop`) va boshqa og'ir jarayonlarni
  to'xtatib qayta ishga tushiring.
- Sabab 2 (o'yin): warm-up kvadratlari ko'rmagan narsalar haydash paytida kompilyatsiya bo'lardi (0.5–1.2 s qotish):
  svetofor "yongan" materiallari (hech kim ushlab turmaydi), Label3D matnlari, kamera ko'rmagan tomondagi
  belgilar, MultiMesh `use_custom_data` varianti, ko'zgular uchun soyasiz quyosh nusxasi (birinchi orqa
  yurishda hamma material qayta). Tuzatish: `ShaderWarmup.register(material)` (svetofor), kvadratlarda
  MultiMesh rang/custom-data bayroqlari, sahna qismlari **tepadan ortografik kamera** bilan ko'rsatiladi
  (`_overhead_camera`), `CourseBuilder`/`Surroundings` bolalari alohida kadrlarda (bitta 3–4 s kadr o'rniga),
  `MirrorViews._split_sun` faqat quyosh soyali bo'lsa.
- Telefon brauzerida sifat ≤1 da quyosh soyasi o'chiq (`EnvironmentSetup.sun_shadows_at`): OpenGL soyali
  quyoshni **additiv o'tish** bilan chizadi (har yoritilgan obyekt ikki marta + soya xaritasi + har materialga
  yana bitta dastur); mashinaning o'z soyasi (`car_shadow.gdshader`) qoladi.
- Daraxtlar: telefonda sifat ≤1 da 2 sektor va bitta toj shakli (`TREE_SECTORS_PHONE`, `_on_phone()`) — 60+ draw
  o'rniga ~20 (telefon brauzerida har draw asosiy oqimga qimmat).
- Hang guard webda o'chiq (`_guard_enabled`): yuklash paytida tab yopilsa "oxirgi safar qotgan" deb eng past
  sifatga tushirardi. Menyuda webda `max_fps=30` yo'q.
- shell.html: `?lang=uz_lat|uz_cyr|ru` → `--lang=` (saqlanmaydi), `?src=app` → ilova ichida (app-card va
  "Ilova" oynasi yo'q, `WebLinks.in_app()`). Mobil ilova (`avtodrom_sim_screen.dart`) shu parametrlarni beradi.
- Telefon tip matni `load.first_web_phone` ("10–20 soniya") — "faqat bir marta" telefonda rost emas.

## 1.0.15 yangiliklari
- Natija xaritasi `ExamMap` (results panelda): yuqoridan ortho kamera, `SubViewport` UPDATE_ONCE, drive dunyosidan; `ExamDirector.track/track_rev` (0.7 m qadam), har jarimaga `pos`. Tarixga track yozilmaydi (`Session.record_result`).
- Instruktor ovozi `InstructorVoice`: `ExamDirector.cue(key)` → `res://audio/voice/<uz|ru>/<key>.ogg|wav`, fayl yo'q bo'lsa jim. Ro'yxat `docs/VOICE_LINES.md` (foydalanuvchi o'zi yozdiradi). Sozlama `voice`.
- Ob-havo: sozlama `weather` day|evening|night|rain. `EnvironmentSetup.LOOKS` (procedural osmon, quyosh/oy, tuman; osmon kesh kaliti `q:look`), `Weather` tuguni: tunda fonar yorug'lik doiralari (`lamp_pool.gdshader`, additive, 1 draw), `Car.enable_beam()` (bitta soyasiz SpotLight, o'chganda energy 0 — yo'qolsa OpenGL shader varianti qayta kompilyatsiya), yomg'ir `rain.gdshader` kamera atrofida silindr (`Weather.LAYER_RAIN`, ko'zgu/xaritada yo'q), `AudioSynth.rain()`, ilashish `set_surface_map(..., [0.78])`. Ho'l yo'l: global shader uniform `wetness` (ground.gdshader).

## Telefon xotirasi / unumdorlik
- Telefon crash "Scudo ERROR: internal map failure (Out of memory)" = mmap soni tugadi: har kadrda GPU
  bufer yaratmang (ImmediateMesh qayta qurish, yangi ArrayMesh/ImageTexture). `RouteGuide` lentasi butun
  marshrut bitta statik mesh + `route_ribbon.gdshader` (s0/s_end uniform); overlay faqat o'zgarganda.
- Xotira tekshiruvi: `--perf` (PERF_MEM: static/objects/resources), `--restart-every=S` (sahna qayta
  yuklanadi), haqiqiy jarayon: scratchpad `rss.ps1` (Godot_v4.7.2-stable_win64.exe — console exe emas!).
- `--perf` oxirida PERF_GROUP: ko'rinadigan geometriya nom bo'yicha (draw manbalari).
- Telefonda: harakat mashinalari HLOD 60 m (yuqori)/45 m; avto render masshtabi piksel byudjeti
  (2.0/1.5/1.0 M px) — 2.7k ekranda 0.85 o'rniga ~0.78.

## Imtihon parametrlari (imtihon sahifasi)
- "Yiqitish" = Settings `exam_fail` → `Session.exam_can_fail()`; o'chiq: 100+ ballda ham to'xtamaydi,
  natija `no_fail` → "IMTIHON TUGADI" (hukmsiz).
- "Yordamchi navigator" = `show_route` → `Session.exam_assist()` (practice/demo da doim true); o'chiq:
  chiziq, mashq kartasi, xabarlar, tayyorgarlik paneli yo'q; start dvigatel + (chap signal yoki ruchnoy
  tushirildi) — faqat dvigatelda boshlansa avtopilot "30 s qimirlamadi" oladi.
- Pauzada "Qaytadan" imtihonda ham bor (ogohlantirish: bu urinish o'tmagan).
- Ball tuzatishlari: sariq chiroqda to'xtab bo'lmasa (v*0.8 + v^2/6 > masofa) №24 yo'q; boks/parallelda joyga
  kirdi = bajarildi (№27 emas, chiziq №17); Gazelle stall_rpm 290 < catch 330 (oldin har startda "o'chdi"
  + №22). C++ testi: har mashina startda stall_count 0.

## To'xtashni hisoblash (2026-12-12)
- **Bitta joy: `exam/stop_watch.gd` (`StopWatch`)** — "mashina rostdan to'xtadi"ni hamma mashq shu orqali so'raydi:
  yer tezligi < 0.14 m/s **0.3 s** davom etsa to'xtash hisoblanadi (chiziqqa sudralib borish to'xtash emas),
  tezlik 0.45 m/s dan oshsa yoki to'xtagan joydan 0.25 m siljisa tugaydi (motor silkitgan mashina hali turgan),
  `held` — dam olish boshlangan paytdan, `total_held` — barcha to'xtashlar yig'indisi. `just_stopped` tikida
  `pos`/`front` — to'xtagan payt holati (keyin sudralgan joy emas).
- **Tuzatilgan asosiy xato:** chiziqdan 3 m dan uzoqda to'xtasa, eski `ex_stop_line` o'sha to'xtashni o'chirib
  tashlardi → keyin yurganda №11 (20 ball) yoki temir yo'lda №25 (**50 ball**). Endi `ex_stop_line`
  yondashuvning yozuvini yuritadi (12 m oynasi: har to'xtash, chiziqqa eng yaqini, umumiy turish vaqti) va
  chiziqni old bufer kesib o'tganda **bir marta** hukm qiladi: to'xtash bor-u uzoq → №4 (5 ball), hech
  to'xtamagan → №11/№25, umumiy turish 3 s dan kam → №12. Mashq rejimida `hint.stop_closer`
  ("chiziqqa yaqinroq to'xtang").
- `ex_hill`: to'xtash chiziqdan 3 m oldinga o'tgan bo'lsa ham to'xtash hisoblanadi → №11 (20), oldin
  "bajarilmadi" №27 (**100 ball**) edi. `ex_intersection`, `ex_box`, `ex_parallel`, `ex_emergency` ham
  `StopWatch` ga o'tdi (emergency: to'xtash vaqti `signal_t - watch.held` — 0.3 s tasdiq kechikishi hisobga olinadi).
- Regress testlar: `--faults=earlystop` (avtopilot chiziqdan 3.5 m oldin qoidaga muvofiq to'xtaydi) →
  kutilgani `{4}`, `{11, 25, 12}` yo'q; `--faults=hillover` (tepalikda chiziqdan 1.5 m o'tib to'xtaydi) →
  `{11}` bor, `{27}` yo'q. O'lchangan farq (2026-12-12): earlystop eski kodda crosswalk 20 + railway 50,
  endi 5 + 5; hillover eski kodda 100 (imtihon yiqilardi), endi 20. `Autopilot.faults` setter'i
  `_plan_stops()` ni qayta chaqiradi (drive.gd faults'ni setup'dan KEYIN beradi).

## Ilova ichidagi so'rovlar: yangilanish va yulduzcha (2026-12-12)
- **Qaror bitta joyda: `autoload/app_prompts.gd` (autoload `Prompts`)** — nima, qachon va qanchalik kam
  so'rash. Holat `user://prompts.cfg` da (sozlamalarda EMAS — "standartga qaytarish" so'rovlarni
  qaytarmasligi kerak): `use` (drives, exams_passed, minutes, launches), `review` (rated, asks, day),
  `update` (skip, asks, day). Kun = unix/86400.
- **Qoidalar:** faqat menyuda, bitta sessiyada bitta savol (`MainMenu._prompted`), menyu chiqqandan 2.5 s keyin
  (`PROMPT_DELAY`), avval yangilanish — bo'lmasa yulduzcha. Yulduzcha: Android (Play) + ≥2 haydash yoki
  o'tgan imtihon yoki 15 daqiqa, 4 kunda bir marta, umri bo'yicha 3 marta, "Baholash" bosilsa boshqa so'ramaydi.
  Haydash 45 s dan qisqa bo'lsa hisoblanmaydi (`Session._note_drive_end`). Web va testlarda (`DebugShots`
  bayroqlari, headless) o'chiq — `Prompts.enabled()`.
- **Yangilanish:** `https://avtodrom.avtotestu.uz/version.json` (manba `deploy/web/version.json`, `__VERSION__`
  ni `build.py` `export_web` yozadi; qo'lda versiya yozsa — o'sha qoladi). Kanal bo'yicha
  (`AppStore.channel()`: android/windows/web/other), `AppStore.compare` raqamli ("1.0.9" < "1.0.23").
  Kuniga bir marta so'raladi; "Keyinroq" 3 marta bosilsa shu versiya tashlab ketiladi (`update_skip`).
  **Android presetlarida `permissions/internet=true`** (oldin faqat VIBRATE edi) — HTTP so'rov uchun shart.
  Play Core (in-app review/update) plagini yo'q: "Baholash" Play sahifasini (`&showAllReviews=true`) ochadi.
- **Oynalar:** `ui/widgets/modal_dialog.gd` (`ModalDialog.open(parent, cfg)`) — soya + panel + **bitta yorqin
  tugma (butun kenglikda, `primary_button`) va ostida xira matn tugmasi** ("ha" va "yo'q" hech qachon bir xil
  ko'rinmasin); `review_prompt.gd` (5 ta bosiladigan yulduz, `Icons` ga `star`/`star_empty` qo'shilgan),
  `update_prompt.gd`. Android "back" = `_hold_dialog` → `dlg.dismiss`.
- Sinash: `--prompt-test=rate|update` (hisoblagichlardan qat'i nazar oynani ko'rsatadi; headless'da ham
  `enabled()` true bo'ladi). Jurnalda `PROMPT review (...)` / `PROMPT update <eski> -> <yangi>`.
  Sozlamalar → Ilova haqida da "Yulduzcha qoldirish" qatori (faqat Android).
- **Oynalarni headless sinash:** `res://tests/prompt_dialogs.tscn -- rate|update [--quit]` (menyusiz;
  panel/tugma o'lchamlarini va matnlarni chop etadi, `AppStore.compare` va `Prompts.review_wanted`
  jadvallarini tekshiradi → `CHECK ok`). `run_tests.py` 5-qadami shu. **Headless menyuning o'zi ishlamaydi**
  (yuklash sahifasi `ShaderWarmup.warm()` da qotadi, `--quit-after-s` ham chiqmaydi) → menyu oynalarini
  surat bilan tekshirish uchun telefon kerak.

## Telefonda sinash: o'rnatilgan ilova (2026-12-12)
- Qurilma: POCO X6 5G (23122PCD1G), Android 16, 2712x1220 (yotiq). `adb` ro'yxatida SmartTV ham turadi —
  **har doim `-s <serial>`** bilan ishlang (`adb devices -l`). Git Bash `/sdcard/...` ni Windows yo'liga
  aylantiradi → `export MSYS_NO_PATHCONV=1`.
- Ishga tushirish: `am start -n .../com.godot.game.GodotApp` "Permission Denial" beradi (u activity
  eksport qilinmagan) → `adb shell monkey -p uz.avtosmart.avtodrom -c android.intent.category.LAUNCHER 1`.
- **O'rnatilgan build buyruq qatori argumentlarini qabul qilmaydi:** Godot 4.7
  `GodotActivity.retrieveCommandLineParamsFromLaunchIntent` `command_line_params` ni faqat eksport
  qilinmagan activity uchun o'qiydi, launcher esa exported (`GodotAppLauncher`) → `--prompt-test`,
  `--autopilot`, `--demo` telefonda yo'q. Sinov yo'li: menyudagi "Namuna" tugmalari va haqiqiy foydalanish.
- Release build'da `print()` logcat'ga tushmaydi → tekshiruv ekran suratlari bilan
  (`adb shell screencap -p /sdcard/x.png` + `adb pull`). Ilova qulaganini
  `adb logcat -b events -d | grep -E "am_kill|am_proc_start"` ko'rsatadi (am_kill sababini yozadi).
- **Tuzoq:** fon build'i (`build.py --android`) adb serverini qayta ishga tushiradi → o'sha paytda ketayotgan
  `adb shell sleep ...` uzilib, buyruq erta qaytadi (o'yin qulagandek ko'rinadi). Uzoq kutishni build bilan
  birga qilmang.
- **Yangilanish oynasini haqiqiy tarmoq bilan sinash:** `app_prompts.gd` dagi `MANIFEST` ni vaqtincha
  `http://127.0.0.1:8099/version.json` qiling, `adb reverse tcp:8099 tcp:8099`, kompyuterda
  `py -m http.server 8099 --bind 127.0.0.1` (manifestda android versiyasi ilovanikidan katta bo'lsin).
  Godot HTTPRequest o'z soketlarida ishlaydi — Android'ning cleartext taqiqi (`usesCleartextTraffic`) unga
  tegishli emas. Sinovdan keyin manbani tiklab **`--android` ni qayta yurgizing**, aks holda export/android
  dagi APK/AAB test URL bilan qoladi. Tekshirish: APK ichidagi `assets/src/autoload/app_prompts.gdc` ning
  md5 si toza build'niki bilan bir xil (Android eksportida pck yo'q — fayllar `assets/` ichida).
- `market://details?id=...&showAllReviews=true` Xiaomi'da "do'konni tanlang" oynasini beradi (Mi App Mall) →
  `https://play.google.com/store/apps/details?id=...` qoladi.
- 1.0.23 reliz APK bilan telefonda tasdiqlangan: toza o'rnatishdan keyin 45 s dan uzun ikkita haydash -
  menyuda yulduzcha oynasi chiqdi; yulduz bosilsa Play sahifasi ochildi va qayta so'ramadi;
  yangilanish oynasi "Sizda 1.0.23 - yangi 1.0.24" + manifest izohi bilan chiqdi, "Keyinroq" dan keyin
  o'sha kuni jim, "Yangilash" Play'ni ochdi; piyodalar o'tish joyi va temir yo'l namunalari 0 ball.

## Relizda tekshiriladigan tuzoqlar (2026-12-14, 1.0.24/25)
- `game/android/build` o'z-o'zidan yo'qolishi mumkin (13-dek. kuni yo'q bo'lgan, `.build_version` qolgan) →
  `build.py --android` `godot-lib.template_release.aar` FileNotFoundError bilan yiqiladi. Qayta o'rnatish:
  `android_source.zip` ni shu papkaga ochish + `.gdignore` + `gradle.properties` da `org.gradle.daemon=false`.
- Fon build buyrug'i oxirida `ls` bo'lsa xabar "exit 0" deydi, eski AAB o'rnida qoladi: `exit=$rc` ni
  chiqaring va AAB vaqtini/versionCode'ini tekshiring (`java -jar tools/bundletool.jar dump manifest`).

## Mashina vizual tuzoqlari
- Kabinadan BodyOuter yashirin (LAYER_EXTERIOR). Gazelle'da `cockpit_shell`: kuzov kabinadan ko'rinadi, ichki
  tomoni `cabin_shell.gdshader` (faqat orqa yuzlar), oyna ichkaridan alohida `GlassInside`; LAYER_INTERIOR
  (17-qatlam) — ko'zgular chizmaydi, `Car.set_interior_audio()` yoqadi.
- Soya proksisi (LOD) kuzovdan chiqib tursa bo'yoqda dog'lar: `shadow_inset` (m) + bo'yoq soya qabul qilmaydi.
- Burilish chiroqlari linza ortida kichik bo'lsa: `turn_glow` [old, yon, orqa] o'lchamlari (`lamp_glow.gdshader`).
- Klaviatura yordami bitta joyda: `ui/widgets/keys_help.gd` (sozlamalar + F1). DriverControls bilan mos tuting.
- OpenGL (gl_compatibility): soya xaritasi mashina soyasini teshik/zinapoya qiladi → `_simple_shadow`, proksi
  yo'q, `car_shadow.gdshader` (yerga quad, kuzov+kabina qutisi quyosh bo'yicha suriladi). Vulkan'da quyosh
  soyasi o'chiq bo'lsa ham shu ko'rinadi. Yo'l yozuvlari alpha scissor (blend bo'lsa soya ustidan chiqadi),
  `RouteGuide` priority 2 → soya 3.
- Chiroqlar: Mobile renderer ~2x da kesadi, OpenGL kesmaydi → 7x qizil oqarib ketadi. `_make_lamp_materials`
  va turn_glow OpenGL'da toza rang + ~0.36x energiya. Test: `car_render_test ... brake q=1` +
  `--rendering-method gl_compatibility --rendering-driver opengl3`.
- Sketchfab manbalari ikki tomonlama chiziladi: yuzlarning yarmi teskari bo'lishi mumkin (Godot'da kuzov
  "yirtiq"). Tekshirish: Blender workbench `show_backface_culling = True` bilan render. Tuzatish:
  `build_onix.py` `weld()` + `orient()` — HAR BIR YUZ uchun ikki tomonga nur (bo'lak bo'yicha emas: Onix
  kuzovida bitta bo'lak ichida aralash edi → orqa qanot/C-ustun teskari), noaniqlari qo'shnidan BFS.
  Onix bitta qatlamli kuzov → `inner_shell` (BodyOuter/Body ning orqa yuzlari `cabin_shell.gdshader`,
  `cull_front`, har ko'rinishda; oynadan narigi tomon ko'rinmaydi). Kabina ichidagi bo'yoq yuzlari
  (eshik ochilishlari) build'da haydovchi ko'zi/markaz tomonga qaraganlari `interior_light`.
  Soya proksisi orqa qanotdan chiqadi → `shadow_inset` 0.05. Kuzovni tekshirish:
  `car_render_test ... onix body` (orqa qanotlar, raqam, oynalar orqali, yuqoridan).
- G'ildirak ovozi: `AudioSynth.squeal()` 620 Hz, yumshoq modulyatsiya (940 Hz + kuchli overton "hushtak" edi);
  `scrub()` siyrak yumshoq donalar (zich qattiq donalar "taraq-taraq"); `Car._follow` tau 0.09/0.25 (ABS pulslari).
- Onix farasi: `head_energy` 1.1 (reflektor butun mesh, 5 da oqarib ketadi); orqa klaster ustida `lamp_glass_red`.
- Gazelle kuzovidagi menyudagi "dog'lar" = Godot import'ining avto-LOD'i (birlashtirilgan normallar yassi
  panelni yamoq-yamoq soyalaydi; 10 m da yoqiladi, yaqin suratlarda yo'q). `gazelle.glb.import`
  `meshes/generate_lods=false`. Tekshirish: `lod_bias=100` bilan menyu suratlari. Normal tekislash/qoplama
  surish (sinab ko'rildi) sabab EMAS edi. Menyuni ko'p burchakdan: `--shot-every=1.25` (aylanma 30 s).
  `inner_shell` + `cockpit_shell` birga: tashqaridan oynalar ichi trim bilan.
- Cobalt farasi: `headlamp.gdshader` linza qobig'iga korpusni chizadi (`bounds`, to'q tutunli xrom, amber,
  pastki xrom chiziq); o'yinchi mashinasida (`recessed`) proyektor va uzoq nur kosasi o'rnida teshik
  (`discard`, part 0 VA 1 — burilish bo'lagi kosa ustida) va orqasida haqiqiy geometriya:
  `vehicle/headlamp_insides.gd` (xrom konus + qora bezel + gumbaz linza; paraboloid kosa + lampochka; yonganda
  emissive). Doira markaz/radiuslari shader va skriptda BIR XIL (0.36w/0.28h, 0.79w/0.14h). Lamp_Head'ning
  2-yuzasi (eski proyektor diski) olib tashlanadi. Harakat ishtirokchilarida eski chizma (arzon). Orqa: alohida mesh qo'shish
  ishlamadi (model ichki qismlari oldida/kuzovdan chiqadi) → `rear_turn_red`: orqa burilish linzasi qizil
  (Lamp_Tail materiali), faqat yonganda amber.
- O'yinchi mashinasi `lod_bias = 4` (telefonda avto-LOD kuzovda "buklangan" qirralar beradi).
- Osmon (`EnvironmentSetup._sky`) sessiyada bitta: radiance bir marta filtrlanadi. Jurnalda
  `LOAD uncovered ... after N ms` — sahifa yopilgan payt (telefondan jurnal so'rang).

## Web telefon profili va ilova WebView'i (2026-11-06)

- **Production'ga eski dvigatel chiqib ketgan edi**: egasining checkout'ida `tools/` gitignore'da,
  shuning uchun yamalgan web shablon yo'q edi va export rasmiy dvigatel bilan ketdi (184 dastur, 14 s
  warm-up, haydashda qotish). Endi `tools/web_template/web_dlink_nothreads_release.zip` git'da
  (`git add -f`), istalgan checkout'dan `py scripts/build.py --web --no-native --publish-web` to'g'ri
  dvigatel bilan chiqaradi. Tekshiruv: `phone_glspy3.js` da `PROGRAMS linked=73` (eski: 184).
- **Ilova (Flutter) WebView'i**: `displayWithHybridComposition: true` — TLHC rejimida kadr 12,3 ms,
  hybrid'da 9,6 ms (Adreno 710), ko'p barmoq to'g'ridan-to'g'ri WebView'ga. O'lchash: ilovada
  `--dart-define=WEBVIEW_DEBUG=true` (+ `AVTODROM_URL=http://localhost:8787/` — faqat manifestga
  vaqtincha `usesCleartextTraffic` qo'yib), `adb forward tcp:9223 localabstract:webview_devtools_remote_<pid>`,
  skript `webtest/phone_webview.js`.
- **Telefon brauzerida doim yengil manzara + telefon mashinasi**: `Settings._detect_web_quality`
  `lite_scenery=true` (WEB_DETECT=3), `Car.MODELS[...]["phone"]` — `assets/cars/lod/<id>_phone.glb`
  (Blender decimate 0.4/0.25/0.5 + shade_smooth_by_angle 42°, 32–39k uchburchak; asl 70–94k).
  Desktopda ko'rish: `--phone-car`. Natija (ilova WebView, 1.5x): to'liq 15,3 ms → yengil 12,7 ms,
  primitivlar 102k → 66k. Mashina sahnaning 9/10 geometriyasi edi — manzara emas.
- **DPR 2 yaramaydi**: WebView'da kanvasni ekranga ko'chirish piksel soniga bog'liq — 1.5x 12,7 ms,
  2x 20 ms. Kanvas 1.5x qoladi, silliqlik MSAA 2x (0-darajada ham). `?dpr=` URL bilan sinash.
- Telefon issiq bo'lsa (uzoq sinovdan keyin) raqamlar 20–30 % yomonlashadi — A/B ni ketma-ket qiling.

## Web telefon: aniqlik, mashina, osmon (2026-11-11)

- **Kanvas telefon brauzerida 2x** (shell.html; zaif telefon — 2 GB yoki 4 yadro — va ilova WebView'i
  `?src=app` 1.5x). Sabab: menyu va HUD ham shu kanvasda chiziladi, 3x ekranda 1.5x yozuvlar xira edi.
  O'lchov (POCO X6 5G, Adreno 710, Chrome, 120 Hz): menyu 1.5x 9,2 ms / 2x 10,5 / 2.5x 12,5 / 3x 16;
  haydash 11,3 → 12,3 ms. 3D qismi `Settings.render_scale()` da piksel byudjeti bilan (0,6 / 1,1 / 1,5 M px).
  Ilova WebView'ida 2x o'lchanmagan (11-06 da 12,7 → 20 ms edi) — telefon + debug ilova bilan qayta o'lchang.
- **Telefon uchun decimate qilingan mashinalar (`*_phone.glb`) olib tashlandi**: kuzov ikki qavatli yupqa
  panel, har qanday collapse uni g'ijimlaydi; normal ko'chirish (Data Transfer) ichki qavatnikini oladi
  (qora uchburchaklar); planar dissolve atigi −3 %. Kuzovni butun qoldirgan nusxa 14–22 % tejardi, xolos.
  Endi hamma joyda to'liq model; telefon pck 34,5 → 28,3 MB.
- **Kunduzgi osmon telefon brauzerida gradient** (`EnvironmentSetup.DAY_PLAIN`, `plain_day_sky()`):
  1k panorama bulutlari xira va tasmali edi. Sinash: `--plain-sky` / `--photo-sky`.
- Eng kuchli telefonlarda (sifat 2) quyosh soyasi: bitta kaskad 40 m (avval 2 ta, 55 m).
- O'lchash: scratchpad `webtest/phone_run.js` (`REAL=1` — haqiqiy ekran, `adb shell input tap` o'yinni
  yotiq holatga o'tkazadi; RAF avg/p95 qatorlari; ekran 120 Hz bo'lsa kadr vaqti 16,7 ms dan pastni
  ko'rsatadi, 60 Hz rejimga tushib qolsa hammasi 16,7 ko'rinadi — `dumpsys display | grep renderFrameRate`).
  Kompyuterda telefon rejimi: `webtest/desk_phone.js` (Playwright, Android UA, 904x407 @3x).

## Play Store oldidan (2026-11-24)
- **Tezlikni yumshatish** (`speed_limiter`, sukut bo'yicha yoqiq; Sozlamalar → Boshqaruv): `Drive._governor()`
  gazni `ExamDirector.speed_limit_kmh()` (20; tezlanish mashqida 40) dan 1 km/soat pastda 3.5 km/soat
  oraliqda so'ndiradi, oshsa yengil tormoz (≤0.3). Avtopilotga ta'sir qilmaydi. Sinov natijasi: gaz to'liq
  bosilganda Nexia/Cobalt ~18.5 km/soat (o'chiq — 50).
- "Grafika pasaytirildi" xabari bir marta (`quality_notice`); keyingi avto-pasaytirishlar jim.
- Android ilova Play'da (2026-11-26, `androidLive: true`). Telefonda sahifa ochilganda `#app-promo` (z 15, aylantirish ogohlantirishidan ustun): Android - Play tugmasi (referrer utm_source=avtodrom_web), iPhone - "tez orada"; X 3 kun, Play bosilsa 30 kun yashirinadi (localStorage `avtodrom-app-promo`). `?src=app` da yo'q. Kichik karta va menyu "Ilova" ham Play'ga olib boradi.
- Windows o'rnatuvchi: media.avtotestu.uz/AvtoSmart-Avtodrom-Setup-<ver>.exe (`windows:` + `WebLinks.WINDOWS`).

## Play Console crashlari (1.0.17, 2026-12-03)
- Asosiy sabab (aniq): Godot 4.7.2 xatosi (godot#124258, 4.8 da tuzatilgan). Android + OpenGL + 3D MSAA + ichki bufer
  (masshtab < 1 yoki adjustment/glow) → `RenderSceneBuffersGLES3::_check_render_buffers` HAR KADRDA yangi FBO yaratadi,
  o'chirmaydi (~5 MB/s) → `Scudo ERROR: internal map failure`. Tuzatish: `EnvironmentSetup.msaa_leaks()` — Android OpenGL'da
  MSAA o'chiq, Godot ≥ 4.8 da o'zi yoqiladi. `project.godot`: `msaa_3d.mobile=0`. **1.0.23 dan** o'z Android dvigatelimizda
  (build nomi `avtosmart`) tuzatilgan va MSAA qaytgan — rasmiy shablon (debug APK) bilan MSAA'ni yoqmang.
- Stack trace'ni o'qish: `Godot_native_debug_symbols.4.7.2.stable.template_release.android.zip` (Godot GitHub relizi; arm64
  .so 750 MB) + NDK `llvm-symbolizer --obj=<so> -f -C -i 0x<pc>`. Avval BuildId mosligini tekshiring (`llvm-readelf -n`;
  rasmiy 4.7.2: 270121fe...).
- `draw_colored_polygon/polyline` har chaqiruvda GPU bufer yaratadi: har kadr qayta chizmang, qatlamni `transform` bilan
  suring (`minimap.gd` namuna; `physics_interpolation_mode = OFF`).
- Telefonda A/B (2026-12-03, POCO X6 5G, imtihon, sifat 1): eski 384 → 3210 MB / 2 daqiqa, yangi 413 MB tekis; sifat 0 da eskisi ham
  oqmaydi. To'liq imtihon 509 s, 3 ta mashina: 445 MB tekis, 25 marta qayta boshlash 408 MB. Usul: o'yin nusxasi, paket nomi `.test`,
  argumentlar `/sdcard/Android/data/<paket>/files/args.txt` dan (release Activity intent argumentlarini tashlab yuboradi), `dumpsys meminfo`.
  `KEYCODE_SLEEP` yubormang: PIN'li telefon qulflanib, o'lchovlar bekor bo'ladi.
- **Har Android relizdan oldin**: `py scripts/phone_soak.py` (telefonda o'rta/yuqori sifatda haydab turganda; xotira o'ssa FAIL).
  Godot hisoblagichlari (PERF_MEM) drayver ichidagi oqishni ko'rmaydi. 1.0.19 (20): pedal/rul/asboblar kamroq qayta chiziladi,
  `Session._change_to` ikki marta yuklashni to'sadi — telefonda hali sinalmagan (2026-12-03).
- **1.0.20 saboqlari:** tree pauzada bo'lsa barmoq ko'tarilgani kelmaydi → `Drive._pause()` hamma boshqaruvni qo'yib yuboradi (gaz bosilgan qolardi). Yangi touch vidjet = `release_touch()` + `Hud.release_touch` ro'yxati. NaN C++ ga kirsa massivdan tashqarini o'qiydi → `VehicleSim::healthy()`. Fayl yozish: `Settings.replace_file`. Headless fuzz: `ShaderWarmup.enabled()` ni o'chiring, aks holda yuklash sahifasi bosishlarni yutadi.
- **Salon (1.0.22):** `blender -b --python pipeline/blender/build_cabin.py -- [mashina]` haydovchi ko'zidan nur yuborib `assets/cars/cabin/<car>.glb` yasaydi (teshik yopiq, ko'rinmas uchburchak yo'q, yorug'lik COLOR.r, oynagacha masofa COLOR.g). Mashina modeli yoki `eye_offset` o'zgarsa qayta yurgizing; `.import` da LOD/tangent o'chiq. Bosh burilishi `CameraRig.HEAD_*` — kattalashtirmang, orqasi yasalmagan. Kuchsiz GPU: to'liq ekranli shaffof ColorRect ham 3,5 ms — `visible=false` qiling.

## Android dvigatel va yuklash tezligi (1.0.23, 2026-12-04)
- **O'z Android dvigateli:** `py scripts/build.py --android-engine` (`C:/gsrc/godot-4.7.2-stable`, NDK 28.2 — `platform/android/detect.py`
  da versiya almashtirilgan, `.orig` bor; `swappy=no`, `production=yes`, `BUILD_NAME=avtosmart`, ~9 daq) → `tools/android_engine/`
  (`libgodot_android.so` + o'sha NDK'ning `libc++_shared.so`, strip). `--android` eksportida `android_engine_templates()` ularni
  `tools/android_engine/android_release.apk` (APK preset vaqtincha `custom_template/release`) va Gradle `godot-lib...aar` ichiga
  qo'yadi (asl aar: `tools/android_engine/godot-lib.stock.aar.bak`; libs/release ichida boshqa `.aar` qoldirmang). Debug APK — rasmiy.
  Yamoqlar: `drivers/gles3/shader_gles3.cpp` (Android'da ham keraksiz standart variantlar kompilyatsiya qilinmaydi — sovuq imtihon
  17,6 → 5,4 s) va `drivers/gles3/storage/render_scene_buffers_gles3.cpp` (MSAA FBO oqishi, godot#124258). Ikkala `.orig` bor.
- **ShaderWarmup:** kamerada `h_offset` bo'lsa kvadratlar ko'rinmasdi (menyu birinchi kadri 4,2 s) — endi siljitilgan; tez qadamlar
  (keshdan, <45 ms) guruhlanadi (8 tagacha) — iliq imtihon 3,65 → 1,1 s; ko'zgu (soyasiz quyosh nusxasi) ham yuklashda
  (`_mirror_begin/_end`: birinchi ko'zgu sahna qismlari bilan BIRGA tepadan chiziladi — alohida kadrda Redmi'da 2,6 s edi; avval
  birinchi orqaga yurishda 0,75 s qotish). Sahna `warmup_camera()` bersa shu kamera ishlatiladi (menyu).
- **OpenGL'da shader varianti beradigan narsalar:** tuman o'chiq/yoqiq (natija xaritasi tumanni o'chirib 2,8 s qotardi — endi
  zichlik 0), soyali/soyasiz quyosh, MultiMesh rang/custom. Yangi SubViewport/Environment qo'shsangiz shularni tekshiring.
- **Fonda yuklash:** `Session.preload_drive()` (menyu ochilgach drive.tscn, menyu→imtihon −0,7 s), menyu qo'shni mashina modellarini
  (`_preload_neighbours`). Headless'da o'chiq (`Session.background_loading()`): dummy renderer oqimlar uchun xavfsiz emas.
- **Menyu (1.0.23):** aylanuvchi shou-zal o'rniga avtodrom surati `assets/ui/menu_backdrop.jpg` (VRAM siqilgan) + mashina shaffof
  SubViewport'da, faqat o'zgarganda chiziladi (`_redraw_car`); kamera `PROJECTION_FRUSTUM` + `frustum_offset` (lens shift) —
  har ekran nisbatida suratning mos qismi (`_layout_showroom`). Suratni qayta olish: `tests/menu_backdrop.tscn` faqat telefonda
  (test nusxa main_scene'i, `[[nom, x, z, yaw, bearing]]`, `MainMenu.backdrop_view` va `BACKDROP_*` bilan bir xil). Menyu mashinasi
  to'qnashuv qobig'isiz (`rest_pose`); `Car.smooth_lamps` va tom balandligi keshlanadi — almashtirish 140–510 → 15–70 ms.
- **Redmi Note 8 (zaif, 2026-12-04):** sovuq imtihon 10,8 s (1.0.22: 35 s), iliq menyu 1,2 / imtihon 1,8 s; haydash 42 fps; 8 daq
  imtihon xotira 304→277 MB; natija oynasi qotishsiz; fuzz 6 daq 0 xato, eng uzun kadr 65 ms. Yangi ob-havo/sozlama birinchi
  marta ~10 s (yangi shader to'plami, keyin keshdan). `HeadlampInsides` model bo'yicha keshlanadi (Cobalt almashtirish 140 → 36 ms).
  Natija oynasida `Engine.max_fps = 30`. Telefon test skriptlari: scratchpad `tools/` (serial ichida qattiq yozilgan).
- `drive.gd` grafikani faqat grafik sozlamalar o'zgarganda qayta qo'llaydi. `--perf` da `DebugShots.mark()` → `PERF_EVENT`
  (PERF_HITCH bilan solishtirish uchun). Sinov bayroqlari: `--start-delay=S`, `--cycle-cars=S`.
