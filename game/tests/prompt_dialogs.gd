extends Node
## The update and rating pages on their own, without the menu around them:
##   ../$G --headless --path . res://tests/prompt_dialogs.tscn -- rate|update
## Headless proves they build and lay out; for a look at them, run it with a
## window (or on the phone). It prints what the page says and how big it is.

func _ready() -> void:
	_check_versions()
	_check_review_rule()
	var which := "rate"
	for arg in OS.get_cmdline_user_args():
		if arg in ["rate", "update"]:
			which = arg
	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.theme = UITheme.get_theme()
	layer.add_child(ui)
	var back := ColorRect.new()
	back.color = Color(0.08, 0.12, 0.1)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(back)
	await get_tree().process_frame
	var dlg := ReviewPrompt.open(ui) if which == "rate" \
			else UpdatePrompt.open(ui, {"version": "1.0.24", "url": "", "notes": ""})
	dlg.closed.connect(func(accepted: bool) -> void: print("DIALOG closed accepted=%s" % accepted))
	await get_tree().process_frame
	await get_tree().process_frame
	_report(which, dlg)
	if "--quit" in OS.get_cmdline_user_args():
		get_tree().quit()


func _report(which: String, dlg: ModalDialog) -> void:
	var panel: PanelContainer = null
	for c in dlg.find_children("*", "PanelContainer", true, false):
		panel = c
		break
	print("DIALOG %s panel=%s viewport=%s" % [which, panel.size if panel else Vector2.ZERO,
			get_viewport().get_visible_rect().size])
	for b: Button in dlg.find_children("*", "Button", true, false):
		if b.text != "":
			print("  button %-26s %s" % [b.text, b.size])
	for l: Label in dlg.find_children("*", "Label", true, false):
		print("  label  %s" % l.text.replace("\n", " "))


## The version numbers the update check compares: part by part, so 1.0.9 is
## below 1.0.23 (as strings it would not be).
func _check_versions() -> void:
	var cases := [
		["1.0.23", "1.0.23", 0], ["1.0.9", "1.0.23", -1], ["1.0.23", "1.0.9", 1],
		["1.1.0", "1.0.99", 1], ["1.0", "1.0.1", -1], ["2.0.0", "1.9.9", 1],
		[" 1.0.24 ", "1.0.23", 1],
	]
	var bad := 0
	for c in cases:
		var got := AppStore.compare(str(c[0]), str(c[1]))
		if got != int(c[2]):
			bad += 1
			print("CHECK FAIL compare(%s, %s) = %d, expected %d" % [c[0], c[1], got, int(c[2])])
	print("CHECK %s (%d version comparisons)" % ["ok" if bad == 0 else "FAILED", cases.size()])


## When a star is worth asking for (Prompts.review_wanted): drives, exams
## passed, minutes, rated, asks so far, the day of the last ask, today.
func _check_review_rule() -> void:
	var day := 20000
	var cases := [
		[0, 0, 0.0, false, 0, -1, false],   # nothing yet: do not ask
		[1, 0, 0.0, false, 0, -1, false],   # one drive is not enough
		[2, 0, 0.0, false, 0, -1, true],    # two drives
		[0, 1, 0.0, false, 0, -1, true],    # an exam passed
		[0, 0, 15.0, false, 0, -1, true],   # a quarter of an hour driven
		[9, 3, 99.0, true, 0, -1, false],   # already rated: never again
		[9, 3, 99.0, false, 3, -1, false],  # asked three times: enough
		[9, 3, 99.0, false, 1, day, false], # asked today
		[9, 3, 99.0, false, 1, day - 3, false], # three days ago: too soon
		[9, 3, 99.0, false, 1, day - 4, true],  # four days ago: ask again
	]
	var bad := 0
	for c in cases:
		var got := Prompts.review_wanted(int(c[0]), int(c[1]), float(c[2]), bool(c[3]), int(c[4]),
				int(c[5]), day)
		if got != bool(c[6]):
			bad += 1
			print("CHECK FAIL review_wanted%s = %s, expected %s" % [c.slice(0, 6), got, c[6]])
	print("CHECK %s (%d rating rules)" % ["ok" if bad == 0 else "FAILED", cases.size()])
