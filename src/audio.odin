package game

import k2 "../karl2d"
import "core:fmt"

AUDIO_MAX_PERCENT :: 100

AudioSettings :: struct {
	music:  int,
	sounds: int,
}

AudioState :: struct {
	settings:     AudioSettings,
	music_stream: k2.Audio_Stream,
}

audio_init :: proc() -> AudioState {
	audio := AudioState {
		settings = {music = 20, sounds = AUDIO_MAX_PERCENT},
	}
	music_stream, err := load_music_from("walking-jazz")
	if err != nil {
		fmt.eprintln(err)
		return audio
	}

	audio.music_stream = music_stream
	k2.set_audio_stream_loop(audio.music_stream, true)
	k2.set_audio_stream_volume(audio.music_stream, audio_gain(audio.settings.music))
	k2.play_audio_stream(audio.music_stream)
	audio_update(audio)
	return audio
}

audio_update :: proc(audio: AudioState) {
	if audio.music_stream != k2.AUDIO_STREAM_NONE do k2.update_audio_stream(audio.music_stream)
}

audio_destroy :: proc(audio: AudioState) {
	if audio.music_stream != k2.AUDIO_STREAM_NONE do k2.destroy_audio_stream(audio.music_stream)
}

audio_set_settings :: proc(audio: ^AudioState, settings: AudioSettings, sounds: SoundsConfig) {
	previous := audio.settings
	audio.settings = settings
	if settings.music != previous.music && audio.music_stream != k2.AUDIO_STREAM_NONE {
		k2.set_audio_stream_volume(audio.music_stream, audio_gain(settings.music))
	}
	if settings.sounds != previous.sounds {
		if previous.sounds == 0 {
			// Karl2D pauses silent effects, so we should discard them before raising the gain
			for _, sound in sounds.by_kind do k2.stop_sound(sound)
		}
		audio_apply_sound_settings(audio^, sounds)
	}
}

audio_apply_sound_settings :: proc(audio: AudioState, sounds: SoundsConfig) {
	gain := audio_gain(audio.settings.sounds)
	for _, sound in sounds.by_kind do k2.set_sound_volume(sound, gain)
}

audio_gain :: proc(percent: int) -> f32 {
	return f32(percent) / 100
}
