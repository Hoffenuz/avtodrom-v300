class_name AppStore
## Where this copy of the app came from, and the addresses it can send the
## player to: the Google Play listing of the Android app, and the installer
## for the computer. The browser version's own links are in WebLinks.

const PACKAGE := "uz.avtosmart.avtodrom"
const PLAY := "https://play.google.com/store/apps/details?id=" + PACKAGE
## The listing opened at its reviews. The Play app claims this address itself
## (an app link), so the player lands in the store, not in a browser tab.
const PLAY_REVIEW := PLAY + "&showAllReviews=true"
const INSTALLER := "https://media.avtotestu.uz/AvtoSmart-Avtodrom-Setup-%s.exe"


## "android" (the app from Google Play), "windows" (the installer), "web"
## (the browser version), or "other" (Linux, macOS, a test build).
static func channel() -> String:
	if OS.has_feature("web"):
		return "web"
	if OS.has_feature("android"):
		return "android"
	if OS.has_feature("windows"):
		return "windows"
	return "other"


## This build's version, as "1.0.23".
static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "1.0.0"))


## Google Play can take a rating from this device. Only the Android app: the
## installer and the browser version have nowhere to put the stars.
static func can_rate() -> bool:
	return channel() == "android"


## Opens the store at the place where a rating is left. Google Play's own
## in-app review card needs the Play Core library (an Android plugin this
## build does not carry), so this is the listing itself.
static func open_rating() -> void:
	OS.shell_open(PLAY_REVIEW)


## A newer version can be fetched on this device.
static func can_update() -> bool:
	return channel() in ["android", "windows"]


## Where the update comes from: what the release said, else this channel's
## usual address.
static func update_url(info: Dictionary) -> String:
	var url := str(info.get("url", ""))
	if url.begins_with("https://") or url.begins_with("market://"):
		return url
	if channel() == "android":
		return PLAY
	return INSTALLER % str(info.get("version", version()))


static func open_update(info: Dictionary) -> void:
	OS.shell_open(update_url(info))


## -1, 0 or 1 by version number, part by part ("1.0.9" is below "1.0.23";
## comparing the strings would not say so).
static func compare(a: String, b: String) -> int:
	var pa := a.strip_edges().split(".")
	var pb := b.strip_edges().split(".")
	for i in maxi(pa.size(), pb.size()):
		var na := int(pa[i]) if i < pa.size() else 0
		var nb := int(pb[i]) if i < pb.size() else 0
		if na != nb:
			return -1 if na < nb else 1
	return 0


static func is_newer(candidate: String, than: String) -> bool:
	return compare(candidate, than) > 0
