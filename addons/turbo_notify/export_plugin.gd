@tool
extends EditorPlugin
## Aggiunge all'APK Android il plugin delle notifiche (addons/turbo_notify/bin/*.aar).
## Serve l'esportazione con "Gradle build" attivo.

var _exp: EditorExportPlugin


func _enter_tree() -> void:
	_exp = TurboNotifyExport.new()
	add_export_plugin(_exp)


func _exit_tree() -> void:
	remove_export_plugin(_exp)
	_exp = null


class TurboNotifyExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "TurboNotify"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["turbo_notify/bin/turbo_notify-release.aar"])
