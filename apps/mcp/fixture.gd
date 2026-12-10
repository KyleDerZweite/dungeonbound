extends SceneTree


func _initialize() -> void:
	_setup.call_deferred()


func _setup() -> void:
	var scene := Control.new()
	scene.name = "SettingsFixture"
	root.add_child(scene)
	current_scene = scene
	if "--in-game" in OS.get_cmdline_user_args():
		var anchor := Button.new()
		anchor.name = "CrawlReportBugButton"
		scene.add_child(anchor)
		return
	var panel := VBoxContainer.new()
	panel.name = "OptionsView"
	scene.add_child(panel)
	var tabs := TabContainer.new()
	tabs.name = "Tabs"
	panel.add_child(tabs)
	var gameplay := VBoxContainer.new()
	gameplay.name = "Gameplay"
	tabs.add_child(gameplay)
	var language := OptionButton.new()
	language.name = "LanguageOption"
	gameplay.add_child(language)
	var display := VBoxContainer.new()
	display.name = "Display"
	tabs.add_child(display)
	var crt := CheckButton.new()
	crt.name = "CRTToggle"
	display.add_child(crt)
