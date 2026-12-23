class_name ReviewPrompt
## "Would you leave a star?" — the page itself. Whether to ask at all is
## Prompts' business; this only draws the question, five stars the player can
## tap, a bright answer and a quiet one.


## Puts the page up over [param parent] and returns it. Accepted (a star, or
## the bright button) means the store should be opened.
static func open(parent: Control) -> ModalDialog:
	var dlg := ModalDialog.open(parent, {
		"title": Loc.t("rate.title"),
		"text": Loc.t("rate.text"),
		"accent": UITheme.CAUTION,
		"icon": "star",
		"primary": Loc.t("rate.go"),
		"secondary": Loc.t("rate.later"),
	})
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	dlg.body.add_child(row)
	# "lit": stars chosen, "hover": stars under the pointer (a phone has none).
	var state := {"lit": 0, "hover": 0}
	var stars: Array[Button] = []
	var redraw := func() -> void:
		for b in stars:
			b.queue_redraw()
	for i in 5:
		var star := Button.new()
		star.flat = true
		star.focus_mode = Control.FOCUS_NONE
		star.custom_minimum_size = Vector2(64, 64)
		star.draw.connect(func() -> void:
			var on := i < maxi(int(state["lit"]), int(state["hover"]))
			Icons.draw(star, "star" if on else "star_empty", star.size * 0.5, 23.0,
					UITheme.CAUTION if on else UITheme.TEXT_FAINT))
		star.mouse_entered.connect(func() -> void:
			state["hover"] = i + 1
			redraw.call())
		star.mouse_exited.connect(func() -> void:
			state["hover"] = 0
			redraw.call())
		star.pressed.connect(func() -> void:
			# The stars light up, then the store opens: the player sees that
			# the tap landed.
			state["lit"] = i + 1
			redraw.call()
			await parent.get_tree().create_timer(0.3).timeout
			if is_instance_valid(dlg):
				dlg.accept())
		stars.append(star)
		row.add_child(star)
	return dlg
