class_name WebLinks
## Links of the browser version: the site and the apps. The page
## (game/web/shell.html) holds them in window.AVTODROM; these are the same
## addresses for a page without it.

const SITE := "https://www.avtotestu.uz/"
const WINDOWS := "https://media.avtotestu.uz/AvtoSmart-Avtodrom-Setup-1.0.15.exe"
const ANDROID := "https://play.google.com/store/apps/details?id=uz.avtosmart.avtodrom"


static func _page(key: String, fallback: String) -> String:
	if not OS.has_feature("web"):
		return fallback
	var v: Variant = JavaScriptBridge.eval("(window.AVTODROM && window.AVTODROM.%s) || ''" % key, true)
	return str(v) if v is String and v != "" else fallback


## The page says the Android app is on Google Play (window.AVTODROM.androidLive).
static func android_live() -> bool:
	if not OS.has_feature("web"):
		return false
	return JavaScriptBridge.eval("!!(window.AVTODROM && window.AVTODROM.androidLive)", true) == true


## The Android app is not out yet: phones get "soon on Google Play", with
## nothing to download. Not inside the AvtoSmart app's own window (?src=app).
static func app_soon() -> bool:
	return OS.has_feature("web_android") and not in_app() and not android_live()


## The page runs inside the AvtoSmart mobile app (opened with ?src=app).
static func in_app() -> bool:
	return _page("src", "") == "app"


## The app for this device to download: Windows the installer, Android
## the Google Play listing once it is out ("" where there is none: iPhone,
## Linux, Mac, inside the AvtoSmart app).
static func app_url() -> String:
	if in_app():
		return ""
	if OS.has_feature("web_windows"):
		return _page("windows", WINDOWS)
	if OS.has_feature("web_android") and android_live():
		return _page("android", ANDROID)
	return ""


## Back to the site in this tab.
static func open_site() -> void:
	var url := _page("site", SITE)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.location.href = %s" % JSON.stringify(url), true)
	else:
		OS.shell_open(url)
