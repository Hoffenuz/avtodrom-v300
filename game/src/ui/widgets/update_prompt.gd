class_name UpdatePrompt
## "A newer version is out" — the page itself. Finding the version is
## Prompts' business; this recommends it, and nothing more: the quiet answer
## closes the page and the app carries on working.


## [param info]: what Prompts found ("version", "url", "notes").
static func open(parent: Control, info: Dictionary) -> ModalDialog:
	var notes := str(info.get("notes", "")).strip_edges()
	var dlg := ModalDialog.open(parent, {
		"title": Loc.t("upd.title"),
		"text": notes if notes != "" else Loc.t("upd.text"),
		"accent": UITheme.INFO,
		"icon": "download",
		"primary": Loc.t("upd.now"),
		"secondary": Loc.t("upd.later"),
	})
	var line := UITheme.label(Loc.t("upd.versions", [AppStore.version(), str(info.get("version", ""))]),
			16, UITheme.TEXT_FAINT)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dlg.body.add_child(line)
	return dlg
