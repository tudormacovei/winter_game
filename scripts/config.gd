@tool
extends Node

const DAY_RESOURCES_PATH: String = "res://data/days/"
const CHARACTER_RESOURCES_PATH: String = "res://data/characters/"
const OBJECTS_SCENES_PATH: String = "res://scenes/object_manipulation/objects"

const MAIN_MENU_SCENE_PATH: String = "res://scenes/UI/main_menu.tscn"

const AMBIENT_AUDIO_STREAMS_PATH: String = "res://audio_assets/ambient"
const SFX_AUDIO_STREAMS_PATH: String = "res://audio_assets/sfx"
const SFX_CONFIG_PATH: String = "res://data/audio/sfx_config.tres" # SfxConfig resource, editable in the Inspector - holds every SFX's base volume
const AUDIO_BUS_AMBIENT := "Ambient"
const AUDIO_BUS_SFX := "SFX"

const AMBIENT_MAIN_MENU_STREAM_NAME: String = "amb_main_menu_faded"

const SCORE_SPECIAL_OBJECT_VAR_KEY_PREFIX: String = "prog_score_special_object_"
const SCORE_SIMPLE_OBJECTS_VAR_KEY: String = "prog_score_simple_objects" # NOTE: This needs to be synced with the variable name in global_variables.tres
const SCORE_SIMPLE_OBJECTS_SMOOTHING_FACTOR: float = 0.2 # Higher value = score will change quicker based on recent performance. Value should be between 0 and 1.

const WINDOW_VAR_KEY: String = "prog_window_background_path"

const DIALOGUE_TAGS: Dictionary = {
    SPRITE_CHANGE = "sprite",
}

#region Game Config

# Window Time of Day Config
# TODO: Determine this at runtime for the default window that is loaded in the scene
const START_DAY_WINDOW_SPRITE_PATH: String = "res://2d_assets/backgrounds/window_transitions/Windowview_small_morelight.webp"
const TIME_OF_DAY_START: float = 0.15 # Default start time of day for the first interaction of a day. Ranges from 0 to 1.
const TIME_OF_DAY_BASE_LERP_SECONDS: float = 6.0 # Baseline duration to transition from one time of day to another

#region Audio Config

# NOTE: Ambient music is handled in the interaction config .tres files instead of here

const LETTER_SPOKE_SFX_NAME: String = "sfx_dialogue_letter"
const LETTER_SPOKE_MAX_PITCH_SCALE: float = 1.3
const LETTER_SPOKE_MIN_PITCH_SCALE: float = 0.7
const LETTER_SPOKE_FREQUENCY: int = 8 # Play a sound every X letters

const CAMERA_SWOOSH_SFX_NAME: String = "sfx_camera_swoosh"

const CANDLE_BLOW_SFX_NAME: String = "sfx_candle_blow"

const OBJECT_COMPLETED_SFX_NAME: String = "sfx_object_completed"

const END_DAY_SFX_NAME: String = "sfx_clock_ticking"

const STICKER_BEGIN_PEEL_SFX_NAME: String = "sfx_begin_peel"
const STICKER_END_PEEL_SFX_NAME: String = "sfx_end_peel"

const PLAYER_DEATH_SFX_NAME: String = "sfx_player_death"
const NOTIFICATION_POP_UP_SFX_NAME: String = "sfx_notification_ding"
const OBJECTS_REMINDER_SFX_NAME: String = "sfx_objects_reminder"

const BLINK_SFX_NAMES: Array[String] = ["sfx_squelch_1", "sfx_squelch_2"]
const BLINK_MAX_PITCH_SCALE: float = 0.9 # TODO: maybe this pitch scale should live at the callsite instead of this config file? For now I am puttin it here in line with the letter pitch
const BLINK_MIN_PITCH_SCALE: float = 0.7


## add const for door slam

#endregion

#region UI Config

const DAY_END_SCREEN_SHOW_TIME_SECONDS: float = 4.0
const OBJECT_STATE_UI_DIALOGUE_END_DELAY_SECONDS: float = 5.0 # Delay before showing the object state UI after a dialogue ends

#endregion

#endregion

#region Text

const DAY_END_SCREEN_MESSAGE: String = "Day %d"
const GAME_END_SCREEN_MESSAGE: String = "You have completed all days."
const DEATH_SCREEN_MESSAGE: String = "You have failed Her."

#endregion
