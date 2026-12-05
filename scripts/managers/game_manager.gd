# Responsible for managing game flow. 
# Days are loaded from specified directory. They are ordered alphabetically by filename and played in sequence.
class_name GameManager
extends Node


const DayDefinition := preload("res://scripts/systems/interactions/day_definition.gd")

# Sticker spawning configuration.
# STICKER_TYPES is the global asset registry; DIFFICULTY_TABLE maps difficulty to indices into STICKER_TYPES
const STICKER_TYPES: Array[PackedScene] = [
	preload("res://scenes/sticker_interaction/sticker_peel/sticker_peel.tscn"),
	preload("res://scenes/sticker_interaction/sticker_peel/sticker_peel_directional.tscn"),
	preload("res://scenes/sticker_interaction/sticker_peel/sticker_peel_timed.tscn"),
]

const DIFFICULTY_TABLE: Array[Dictionary] = [
	{"types": [0], "fraction": 0.50}, # 0: peel only
	{"types": [0, 1], "fraction": 0.60}, # 1: + directional
	{"types": [0, 1, 2], "fraction": 0.70}, # 2: + timed
	{"types": [0, 1, 2], "fraction": 0.80}, # 3
	{"types": [0, 1, 2], "fraction": 0.90}, # 4
	{"types": [0, 1, 2], "fraction": 1.00}, # 5
]

const MAX_DIFFICULTY: int = 5
var current_difficulty: int = 5 # hardcoded for now; will be driven by game progression later


## Returns the eligible sticker scenes and count fraction for the given difficulty.
static func get_sticker_spawn_config(difficulty: int) -> Dictionary:
	var clamped: int = clampi(difficulty, 0, MAX_DIFFICULTY)
	var row: Dictionary = DIFFICULTY_TABLE[clamped]
	var types: Array[PackedScene] = []
	for idx in row["types"]:
		types.append(STICKER_TYPES[idx])
	return {"types": types, "fraction": row["fraction"] as float}

@onready var workbench := %WorkbenchView
@onready var ui_manager := %UIManager
@onready var health_manager: HealthManager = %HealthManager
@onready var time_manager := %TimeManager
@onready var interaction_config_controller: InteractionConfigController = %InteractionConfigController

var _day_resources: Array[DayDefinition] = []
var _character_dict: Dictionary = {} # Key: display_name, Value: CharacterDefinition
var _character_animator: CharacterAnimator = null # animator of the current interaction's view, null when the view has none

var current_day_index: int = -1
var current_interaction_index: int = -1
var is_dialogue_running: bool = false
var current_dialogue_balloon = null
var is_interaction_change_paused: bool = false

# Interaction cancelling variables
# Starting a new interaction invalidates previous interaction tokens. This is used to cancel pending interactions and only start the most recent one.
# NOTE: GDScript is single threaded by default. Cancelling logic could look like a race condition, but it doesn't seem to be in practice. 
var _interaction_start_pending: bool = false
var _interaction_start_token: int = 0

func _ready():
	get_tree().paused = false
	GameState.is_player_input_locked = false
	is_interaction_change_paused = false
	
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended)
	DialogueManager.got_dialogue.connect(_on_dialogue_line_started)
	workbench.connect("all_objects_completed", _on_all_objects_completed)
	tree_exiting.connect(_on_tree_exiting)

	GameState.connect("day_started", health_manager.reset_health.unbind(1)) # reset HP needed on day start so debug skips also reset HP
	GameState.connect("day_ended", health_manager.reset_health.unbind(1)) # reset HP on day end to remove low-HP effects

	if GameState.has_signal("player_died"):
		GameState.connect("player_died", Callable(self, "_on_player_died"))

	if GameState.has_signal("life_lost"):
		GameState.connect("life_lost", Callable(self, "_on_life_lost"))

	if GameState.has_signal("day_end_screen_shown"):
		GameState.connect("day_end_screen_shown", Callable(self, "_on_day_end_screen_shown"))

	_load_day_resources()
	_load_character_resources()
	_restore_progress_from_save()

	if not health_manager.is_node_ready():
		await health_manager.ready
	GameState.day_started.emit(current_day_index)
	_play_next_interaction()

	GameState.game_manager = self
	DialogueFuncs.register_game_manager(self)
	if OS.is_debug_build():
		DebugUI.register_debug_target(self)

#region Dialogue Functions

func dialogue_add_object_to_workbench(object_name: String):
	_add_object_to_workbench(load(Config.OBJECTS_SCENES_PATH + "/" + object_name + ".tscn"))

func dialogue_get_object_count() -> int:
	if not workbench:
		Utils.debug_error("GameManager: Workbench not ready. Cannot count active objects.")
		return -1

	return workbench.get_object_count()

func dialogue_get_max_lives() -> int:
	return health_manager.get_max_lives()

func dialogue_get_remaining_lives() -> int:
	return health_manager.get_remaining_lives()

func dialogue_kill_player(action = DialogueFuncs.KillPlayerAction.SHOW_DEATH_SCREEN):
	if debug_disable_death:
		push_warning("GameManager:dialogue_kill_player Debug disabled death, will skip player kill.")
		return

	is_interaction_change_paused = true # NOTE: All actions below result in re-loading the current scene, so this flag is guaranteeed to be reset correctly.

	_force_stop_dialogue()
	
	if action == DialogueFuncs.KillPlayerAction.RETURN_TO_MAIN_MENU:
		var main_menu_scene: PackedScene = load(Config.MAIN_MENU_SCENE_PATH)
		get_tree().change_scene_to_packed(main_menu_scene)
	elif action == DialogueFuncs.KillPlayerAction.SHOW_DEATH_SCREEN:
		health_manager.kill_player()
	else:
		Utils.debug_error("GameManager:dialogue_kill_player Invalid action: %s" % action)

func dialogue_force_start_next_interaction():
	_force_stop_dialogue()
	_play_next_interaction()

func dialogue_exit_characters(display_names: Array):
	if _character_animator == null:
		Utils.debug_error("GameManager: Character animator not loaded. Aborting character exit for '%s'. This should not happen" % str(display_names))
		return
	var characters: Array[CharacterDefinition] = []
	for display_name in display_names:
		var character: CharacterDefinition = _character_dict.get(display_name)
		if character == null:
			Utils.debug_error("GameManager: Dialogue asked unknown character '%s' to exit" % display_name)
			continue
		characters.append(character)
	_character_animator.exit_characters(characters)

#endregion

#region Data Loading Functions

func _load_day_resources():
	_day_resources.clear()

	var files = Array(ResourceLoader.list_directory(Config.DAY_RESOURCES_PATH))

	# Sort filenames alphabetically
	files.sort()
	for f in files:
			var resource = load(Config.DAY_RESOURCES_PATH + f)
			if resource and resource is DayDefinition:
				_day_resources.append(resource)
				print("GameManager: Loaded day from file '%s'" % f)
			elif resource:
				push_warning("Day resource '%s' is not a valid DayDefinition and will not be considered." % f)

func _load_character_resources():
	_character_dict.clear()

	var files = Array(ResourceLoader.list_directory(Config.CHARACTER_RESOURCES_PATH))
	for f in files:
			var resource = load(Config.CHARACTER_RESOURCES_PATH + f)
			if resource and resource is CharacterDefinition:
				if resource.display_name in _character_dict:
					push_warning("Character resource '%s' has duplicate display name '%s' and will be skipped." % [f, resource.display_name])
					continue
				
				_character_dict[resource.display_name] = resource
				print("GameManager: Loaded character '%s' from file '%s'" % [resource.display_name, f])
			elif resource:
				push_warning("Character resource '%s' is not a valid CharacterDefinition and will not be considered." % f)

#endregion

func _restore_progress_from_save() -> void:
	current_day_index = 0
	current_interaction_index = -1
	if not SaveManager.does_save_exist():
		return

	var saved_day: int = SaveManager.get_saved_day_index()
	if saved_day >= 0 and saved_day < _day_resources.size():
		current_day_index = saved_day
	else:
		Utils.debug_error("GameManager: Saved day index %d is invalid. Resetting to day 0." % saved_day)

	var saved_interaction: int = SaveManager.get_saved_interaction_index()
	if saved_interaction >= 0:
		var max_interactions: int = _day_resources[current_day_index].interactions.size() - 1
		current_interaction_index = clampi(saved_interaction - 1, -1, max(max_interactions, 0)) # Subtract 1 to account for _play_next_interaction() incrementing it
		_update_time_of_day(true) # Restore time of day to the saved interaction's progress without lerping
	else:
		Utils.debug_error("GameManager: Saved interaction index %d is invalid. Resetting to interaction 0." % saved_interaction)

func _check_stale_interaction_start(token: int) -> bool:
	var stale: bool = token != _interaction_start_token
	if stale:
		_interaction_start_pending = false
		print("GameManager: Stale interaction start.")
		
	return stale

func _play_next_interaction():
	if _interaction_start_pending:
		return
	if is_interaction_change_paused:
		return

	_interaction_start_token += 1
	var current_start_token = _interaction_start_token
	_interaction_start_pending = true

	# Traverse day and interaction arrays
	current_interaction_index += 1
	if current_interaction_index >= _day_resources[current_day_index].interactions.size():
		# Fire day_ended before showing end-of-day UI, to have a clean screen
		GameState.day_ended.emit(current_day_index)

		if current_day_index + 1 >= _day_resources.size():
			_interaction_start_pending = false
			SaveManager.save_game(current_day_index + 1, 0)
			print("GameManager: All days completed!")
			ui_manager.show_game_end_screen()
			return

		await ui_manager.show_day_end_screen(_day_resources[current_day_index])
		if _check_stale_interaction_start(current_start_token):
			return

		current_day_index += 1
		current_interaction_index = 0

		GameState.day_started.emit(current_day_index)

	var interaction = _day_resources[current_day_index].interactions[current_interaction_index]
	if not interaction:
		_interaction_start_pending = false
		Utils.debug_error("Interaction data is invalid for day %d interaction %d" % [current_day_index + 1, current_interaction_index])
		return
	
	if not interaction.dialogue:
		_interaction_start_pending = false
		Utils.debug_error("Dialogue is invalid for day %d interaction %d" % [current_day_index + 1, current_interaction_index])
		return

	# Skip interaction if its predicate evaluates to false
	var pred = interaction.predicate
	if pred != null and (pred is VariablePredicate and not pred.evaluate()):
		_interaction_start_pending = false
		print("GameManager: Skipping day %d interaction %d due to predicate." % [current_day_index, current_interaction_index])
		_play_next_interaction()
		return

	_update_time_of_day()

	await interaction_config_controller.apply_config(interaction.config)
	if _check_stale_interaction_start(current_start_token):
		return

	_character_animator = interaction_config_controller.get_character_animator()
	if _character_animator:
		_character_animator.exit_all() # characters of the previous interaction leave first. Every character enters on its first spoken line

	# Wait for start delay
	if not (OS.is_debug_build() and debug_disable_interaction_delay):
		await get_tree().create_timer(interaction.start_delay_seconds).timeout
		if _check_stale_interaction_start(current_start_token):
			return

	# Start the character interaction
	current_dialogue_balloon = DialogueManager.show_dialogue_balloon_scene(interaction.config.dialogue_balloon_scene, interaction.dialogue, "initialize_local_variables", [GameState])
	ui_manager.set_balloon_layer(current_dialogue_balloon)
	call_deferred("_deferred_connect_spoke_signal") # NOTE: Nodes inside the dialogue balloon are not created at this point, so we cannot connect signals to them.
	is_dialogue_running = true

	workbench.reset_workbench()
	for object_scene: PackedScene in interaction.objects:
		_add_object_to_workbench(object_scene)

	_interaction_start_pending = false

	if interaction.should_save_on_start:
		SaveManager.save_game(current_day_index, current_interaction_index)
		
	print("GameManager: Starting day %d interaction %d" % [current_day_index, current_interaction_index])

# Next interaction is played when dialogue ends and there are no more objects on the workbench
func _try_play_next_interaction():
	if is_dialogue_running or _interaction_start_pending:
		return
	if not workbench.is_workbench_empty():
		ui_manager.try_show_object_state_ui(Config.OBJECT_STATE_UI_DIALOGUE_END_DELAY_SECONDS)
		return

	_play_next_interaction()

#region Helper Functions

func _force_stop_dialogue():
	if not is_dialogue_running:
		return

	# NOTE: Dialogue balloon needs to be manually cleaned up. DialogueManager only cleans it up when last dialogue line is reached.
	if current_dialogue_balloon and not current_dialogue_balloon.is_queued_for_deletion():
		current_dialogue_balloon.queue_free()
		current_dialogue_balloon = null

	# set this before emitting dialogue ended, led to some issues with the debug menu breaking dialogues when skipping days
	is_dialogue_running = false

	# NOTE: Emitting the dialogue ended signal will let other systems cleanup for themselves.
	# TODO: Would be nice to cleanup calls like this and not call the emit of other objects
	DialogueManager.dialogue_ended.emit(_day_resources[current_day_index].interactions[current_interaction_index].dialogue)

func _update_time_of_day(force_no_lerp: bool = false):
	if not time_manager:
		return
	
	var day_def: DayDefinition = _day_resources[current_day_index]

	var start_time: float = day_def.get_start_time()

	var total_interactions: int = day_def.interactions.size()
	var day_progress: float = float(current_interaction_index) / max(1, total_interactions - 1)

	# TODO: First interaction of a day TOD change pops in. Instead, do it during EOD screen to hide it from the player.
	var do_lerp: bool = !force_no_lerp and current_interaction_index > 0 # Don't lerp on the first interaction

	time_manager.set_target_time_of_day(day_progress, do_lerp, start_time)

func _add_object_to_workbench(object_scene: PackedScene):
	var object = workbench.add_object(object_scene)
	if object == null:
		return
		
	object.connect("object_completed", _on_object_completed)
	health_manager.register_object(object)

func _deferred_connect_spoke_signal():
	if current_dialogue_balloon and current_dialogue_balloon.dialogue_label:
		current_dialogue_balloon.dialogue_label.connect("spoke", _on_dialogue_letter_spoke)
		if _character_animator:
			# character animations skip together with the text
			current_dialogue_balloon.dialogue_label.connect("skipped_typing", _character_animator.skip_animations)
		return

	call_deferred("_deferred_connect_spoke_signal") # Try again if dialogue label is not available yet

#endregion

#region Signals

## Clean up active dialogue when leaving the scene (pause menu -> main menu).
## Without this DialogueManager (which is an autoload) retains stale dialogue state accross scene changes
func _on_tree_exiting():
	# Disconnect local functions from the dialogueManager to ensure the emit() below does not trigger
	# these functions while we are exiting the tree (this is spaghetti asf)
	DialogueManager.dialogue_ended.disconnect(_on_dialogue_ended)
	DialogueManager.got_dialogue.disconnect(_on_dialogue_line_started)

	_force_stop_dialogue()
	
func _on_object_completed(object_name: String, is_special_object: bool, completed_stickers: int, total_stickers: int):
	var sticker_completion_percentage = 100 if total_stickers == 0 else int(float(completed_stickers) / total_stickers * 100)
	if total_stickers == 0:
		Utils.debug_error("Object '%s' has NO stickers! Its sticker completion percentage is set to 100." % object_name)

	# Update sabotage variables
	if is_special_object:
		Variables.add_or_modify_special_object_var(object_name, sticker_completion_percentage)
	else:
		# For simple objects aggregated score, use EMA calculation  
		var current_score = Variables.get_var(Config.SCORE_SIMPLE_OBJECTS_VAR_KEY)
		var new_score = current_score * (1 - Config.SCORE_SIMPLE_OBJECTS_SMOOTHING_FACTOR) + sticker_completion_percentage * Config.SCORE_SIMPLE_OBJECTS_SMOOTHING_FACTOR
		Variables.set_var(Config.SCORE_SIMPLE_OBJECTS_VAR_KEY, int(new_score))

func _on_all_objects_completed():
	_try_play_next_interaction()

func _on_dialogue_ended(_resource):
	is_dialogue_running = false
	if _character_animator:
		_character_animator.exit_all()
	_try_play_next_interaction()

func _on_dialogue_line_started(dialogue_line):
	if _character_animator == null:
		return

	# A dialogue line without a speaker is considered narration
	if dialogue_line.character.is_empty():
		_character_animator.set_narration()
		return

	var character: CharacterDefinition = _character_dict.get(dialogue_line.character)
	if character == null:
		Utils.debug_error("GameManager: Dialogue line references unknown character '%s'" % dialogue_line.character)
		_character_animator.set_narration()
		return
	if not _character_animator.has_sprite_for(character):
		_character_animator.set_narration()
		return

	var expression_tag: String = dialogue_line.get_tag_value(Config.DIALOGUE_TAGS.SPRITE_CHANGE)
	_character_animator.set_speaker(character, expression_tag)

var letter_spoke_counter = 0
func _on_dialogue_letter_spoke(_letter: String, _letter_index: int, _speed: float):
	letter_spoke_counter += 1
	if letter_spoke_counter % Config.LETTER_SPOKE_FREQUENCY == 0:
		letter_spoke_counter = 0
		AudioManager.on_letter_spoke()

func _on_life_lost():
	AudioManager.play_sfx(Config.CANDLE_BLOW_SFX_NAME)

func _on_day_end_screen_shown():
	AudioManager.play_sfx(Config.END_DAY_SFX_NAME)

func _on_player_died():
	if debug_disable_death:
		GameState.is_player_input_locked = false
		return
		
	if _character_animator:
		_character_animator.clear()
	await ui_manager.show_death_screen()

	AudioManager.stop_ambient()
	AudioManager.play_sfx(Config.PLAYER_DEATH_SFX_NAME)

	get_tree().paused = true

#endregion

#region Debug

var debug_disable_death: bool = false
var debug_disable_interaction_delay: bool = false

func debug_get_current_day_index() -> int:
	return current_day_index

func debug_get_current_interaction_index() -> int:
	return current_interaction_index

func debug_get_current_dialogue() -> String:
	if current_day_index >= _day_resources.size() or current_interaction_index >= _day_resources[current_day_index].interactions.size():
		return "None"

	var interaction = _day_resources[current_day_index].interactions[current_interaction_index]
	if not interaction:
		return "None"
	if not interaction.dialogue:
		return "None"
	return interaction.dialogue.resource_path

func debug_play_next_interaction():
	if ui_manager.debug_try_continue_day_end_screen():
		print("Debug: Day end screen continued.")
		return # The suspended _play_next_interaction() will resume and continues the flow

	if current_day_index >= _day_resources.size():
		Utils.debug_alert("Debug: Cannot play next interaction. All days have been completed.")
		return
	
	_interaction_start_pending = false
	_interaction_start_token += 1
	if _character_animator:
		_character_animator.clear()
	print("Debug: Cancelling pending interaction...")

	if not workbench.is_workbench_empty():
		workbench.reset_workbench()

	if is_dialogue_running:
		print("Debug: Skipping to next interaction. Cleaning dialogue state...")
		_force_stop_dialogue()
		return # NOTE: Early out since stopping dialogue will skip to the next interaction by default

	print("Debug: Starting next interaction...")
	_play_next_interaction()

func debug_start_day(day_number: int):
	if day_number < 0 or day_number >= _day_resources.size():
		Utils.debug_alert("Debug: Invalid day number %d. Must be between 0 and %d" % [day_number, _day_resources.size() - 1])
		return

	ui_manager.debug_hide_game_end_screen()
	current_day_index = day_number
	GameState.day_started.emit(current_day_index)
	current_interaction_index = -1

	print("Debug: Starting day %d" % day_number)
	debug_play_next_interaction()

#endregion
