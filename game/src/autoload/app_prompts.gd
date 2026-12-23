extends Node
## When the app may ask the player something, and how often — in one place.
##
## Two questions: "a newer version is out, update?" and "would you leave a
## star?". The rules are the same for both: only in the menu, never during a
## drive, at most one question a session, and only once the player has really
## used the app. What was asked and when lives in user://prompts.cfg, not in
## the settings — the settings are the player's, and "reset to defaults" must
## not bring the rating page back.
##
## This node only decides and remembers. The pages themselves are
## ui/widgets/review_prompt.gd and ui/widgets/update_prompt.gd, and the menu
## is what puts them up.

## A newer version than this one was announced; the dictionary holds
## "version", "url" and "notes" (already in the player's language).
signal update_found(info: Dictionary)

const PATH := "user://prompts.cfg"
## What the release says the newest version is: deploy/web/version.json,
## published with the browser version (scripts/build.py --publish-web).
const MANIFEST := "https://avtodrom.avtotestu.uz/version.json"
const HTTP_TIMEOUT := 8.0

## A star is worth asking for after this much use: two drives, or one exam
## passed, or a quarter of an hour behind the wheel.
const REVIEW_AFTER_DRIVES := 2
const REVIEW_AFTER_MINUTES := 15.0
## Never more than three times, and never twice within four days.
const REVIEW_MAX_ASKS := 3
const REVIEW_GAP_DAYS := 4
## An update is offered once a day, and after three "later"s that version is
## left alone.
const UPDATE_MAX_ASKS := 3
## A drive shorter than this was a look around, not a drive.
const DRIVE_MIN_S := 45.0

var drives := 0
var exams_passed := 0
var minutes := 0.0
var launches := 0
var rated := false
var review_asks := 0
var review_day := -1
var update_skip := ""
var update_asks := 0
var update_day := -1

## "rate" / "update": the page is put up whatever the counters say
## ("--prompt-test=rate", for a look at it on a computer).
var _forced := ""
var _looked := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--prompt-test="):
			_forced = arg.substr(14)
	_load()
	# The automated checks leave the file alone (DebugShots has read its
	# arguments by now: this autoload comes after it).
	if enabled():
		launches += 1
		_save()


## Days since 1970: enough for "not again today" and "not within four days",
## and it survives a clock that jumps.
static func _today() -> int:
	return int(Time.get_unix_time_from_system() / 86400.0)


## Asking at all: not in the automated checks, and not in the browser (the
## page has its own card for the app, and nothing to update).
func enabled() -> bool:
	if _forced != "":
		return true
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return false
	return DebugShots.quit_after <= 0.0 and DebugShots.shot_dir == "" and DebugShots.menu_page == ""


# ------------------------------------------------------------------ what the player did
## A drive has ended (any mode). Short looks around do not count.
func note_drive(seconds: float) -> void:
	if not enabled() or Session.demo or seconds < DRIVE_MIN_S:
		return
	drives += 1
	minutes += seconds / 60.0
	_save()


## An exam or exercise was seen through to its result sheet.
func note_result(result: Dictionary) -> void:
	if not enabled() or Session.demo:
		return
	if bool(result.get("passed", false)) and not bool(result.get("practice", false)):
		exams_passed += 1
		_save()


# ------------------------------------------------------------------ the rating page
func review_due() -> bool:
	if _forced == "rate":
		return true
	if not enabled() or not AppStore.can_rate():
		return false
	return review_wanted(drives, exams_passed, minutes, rated, review_asks, review_day, _today())


## The counters alone, so the rule can be read and checked on its own
## (tests/prompt_dialogs.gd); where the app runs is review_due()'s business.
static func review_wanted(p_drives: int, p_passed: int, p_minutes: float, p_rated: bool,
		p_asks: int, p_day: int, p_today: int) -> bool:
	if p_rated or p_asks >= REVIEW_MAX_ASKS:
		return false
	if p_day >= 0 and p_today - p_day < REVIEW_GAP_DAYS:
		return false
	return p_drives >= REVIEW_AFTER_DRIVES or p_passed > 0 or p_minutes >= REVIEW_AFTER_MINUTES


## The page went up (asked or not answered is the same thing for the count).
func review_asked() -> void:
	review_asks += 1
	review_day = _today()
	_save()


## The player went to the store: never ask again.
func review_done() -> void:
	rated = true
	_save()


# ------------------------------------------------------------------ the update page
## Asks the release what the newest version is; the answer arrives as
## [signal update_found]. Once per run, from the menu.
func look_for_update() -> void:
	if _looked:
		return
	_looked = true
	if _forced == "update":
		update_found.emit({"version": "9.9.9", "url": "", "notes": ""})
		return
	if not enabled() or not AppStore.can_update():
		return
	if update_day == _today():
		return # already asked today
	var req := HTTPRequest.new()
	req.timeout = HTTP_TIMEOUT
	add_child(req)
	req.request_completed.connect(func(_result: int, code: int, _headers: PackedStringArray,
			body: PackedByteArray) -> void:
		_on_manifest(code, body)
		req.queue_free())
	# The version in the address keeps a cache from answering for the old one.
	if req.request(MANIFEST + "?v=" + AppStore.version()) != OK:
		req.queue_free()


func _on_manifest(code: int, body: PackedByteArray) -> void:
	if code != 200:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not data is Dictionary:
		return
	var manifest: Dictionary = data
	var info: Dictionary = {}
	if manifest.get(AppStore.channel()) is Dictionary:
		info = manifest[AppStore.channel()]
	var newest := str(info.get("version", manifest.get("version", "")))
	if newest == "" or not AppStore.is_newer(newest, AppStore.version()):
		return
	if update_skip == newest:
		return # three "later"s for this one: leave it alone
	update_found.emit({
		"version": newest,
		"url": str(info.get("url", "")),
		"notes": Loc.pick(info.get("notes", manifest.get("notes", ""))),
	})


## The page went up and the player closed it with "later".
func update_postponed(version: String) -> void:
	update_asks += 1
	update_day = _today()
	if update_asks >= UPDATE_MAX_ASKS:
		update_skip = version
		update_asks = 0
	_save()


## The player went to the store: not again today (the update may still be
## on its way), and the counter starts over.
func update_taken() -> void:
	update_day = _today()
	update_asks = 0
	_save()


# ------------------------------------------------------------------ the file
func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	drives = int(cfg.get_value("use", "drives", 0))
	exams_passed = int(cfg.get_value("use", "exams_passed", 0))
	minutes = float(cfg.get_value("use", "minutes", 0.0))
	launches = int(cfg.get_value("use", "launches", 0))
	rated = bool(cfg.get_value("review", "rated", false))
	review_asks = int(cfg.get_value("review", "asks", 0))
	review_day = int(cfg.get_value("review", "day", -1))
	update_skip = str(cfg.get_value("update", "skip", ""))
	update_asks = int(cfg.get_value("update", "asks", 0))
	update_day = int(cfg.get_value("update", "day", -1))


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("use", "drives", drives)
	cfg.set_value("use", "exams_passed", exams_passed)
	cfg.set_value("use", "minutes", snappedf(minutes, 0.1))
	cfg.set_value("use", "launches", launches)
	cfg.set_value("review", "rated", rated)
	cfg.set_value("review", "asks", review_asks)
	cfg.set_value("review", "day", review_day)
	cfg.set_value("update", "skip", update_skip)
	cfg.set_value("update", "asks", update_asks)
	cfg.set_value("update", "day", update_day)
	var err := Settings.replace_file(PATH, cfg.encode_to_text())
	if err != OK:
		push_warning("Prompt state could not be saved: %s" % error_string(err))
