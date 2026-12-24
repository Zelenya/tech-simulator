#+build !js
package game

@(require) import "core:encoding/json"
@(require) import "core:fmt"
@(require) import "core:os"
@(require) import "core:time"

when DESKTOP_DEBUG {
	dev_file_exists :: os.is_file

	// Debug builds follow the checkout they were built from, even when launched elsewhere
	dev_path :: proc(relative: string) -> string {
		path, err := os.join_path({os.dir(#file), "..", relative}, context.temp_allocator)
		if err != nil do panic("Failed to allocate development path")
		return path
	}

	read_asset_file :: proc(directory, name: string) -> ([]byte, Maybe(string)) {
		path := dev_path(fmt.tprintf("assets/%s/%s", directory, name))
		data, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil {
			return nil, fmt.tprintf("Failed to read asset '%s': %v", path, os.error_string(err))
		}
		return data, nil
	}

	config_write_time :: proc() -> (time.Time, Maybe(string)) {
		path := dev_path("assets/config/game.json")
		stamp, err := os.last_write_time_by_name(path)
		if err != nil {
			return {}, fmt.tprintf("Failed to read config write time '%s': %v", path, os.error_string(err))
		}
		return stamp, nil
	}

	Snapshot :: struct {
		difficulty:      Difficulty,
		seed:            Maybe(u32),
		// Note: pick count is the zero-based wave index
		modifier_picks:  []ModifierKind,
		score:           u32,
		lives:           i8,
		elapsed_seconds: f32,
	}

	SnapshotRaw :: struct {
		difficulty:      string,
		seed:            Maybe(u32) `json:"seed,omitempty"`,
		modifier_picks:  []string,
		score:           u32,
		lives:           i8,
		elapsed_seconds: f32,
	}

	// The game never writes this one (read-only)
	DEV_SNAPSHOT_PATH :: "dev/run.json"
	// The game optionally writes here at the end of the run
	DEV_HISTORY_DIRECTORY :: "dev/history"

	snapshot_load :: proc(path: string) -> (snapshot: Snapshot, err: Maybe(string)) {
		data, data_err := os.read_entire_file(path, context.temp_allocator)
		if data_err != nil {
			return {}, fmt.tprintf("Failed to read snapshot from '%v': %v", path, os.error_string(data_err))
		}

		return snapshot_decode(data)
	}

	snapshot_decode :: proc(data: []byte) -> (snapshot: Snapshot, err: Maybe(string)) {
		raw_json: json.Value
		json_err := json.unmarshal(data, &raw_json, allocator = context.temp_allocator)
		if json_err != nil {
			return {}, fmt.tprintf("Failed to decode snapshot JSON: %v", json_err)
		}

		root, root_ok := raw_json.(json.Object)
		if !root_ok do return {}, "Snapshot must be a JSON object"
		fields := (map[string]json.Value)(root)

		difficulty_name, difficulty_ok := fields["difficulty"].(json.String)
		if !difficulty_ok do return {}, "The difficulty string is required"
		difficulty, difficulty_valid := difficulty_from_string(difficulty_name).?
		if !difficulty_valid do return {}, fmt.tprintf("Unexpected difficulty: '%v'", difficulty_name)
		snapshot.difficulty = difficulty

		if value, present := fields["seed"]; present {
			seed, ok := value.(json.Integer)
			if !ok || seed < 0 || seed > i64(max(u32)) {
				return {}, "Snapshot seed must be an integer between 0 and 4294967295"
			}
			snapshot.seed = u32(seed)
		}

		score, score_ok := fields["score"].(json.Integer)
		if !score_ok do return {}, "The score integer is required"
		if score < 0 || score > i64(max(u32)) do return {}, fmt.tprintf("Unexpected snapshot value: '%v'", score)
		snapshot.score = u32(score)

		lives, lives_ok := fields["lives"].(json.Integer)
		if !lives_ok do return {}, "The lives integer is required"
		if (lives < -128 || lives > 127) do return {}, fmt.tprintf("Unexpected lives value: '%v'", lives)
		snapshot.lives = i8(lives)

		#partial switch value in fields["elapsed_seconds"] {
		case json.Integer:
			if value < 0 do return {}, "Snapshot elapsed_seconds must be nonnegative"
			snapshot.elapsed_seconds = f32(value)
		case json.Float:
			if value < 0 do return {}, "Snapshot elapsed_seconds must be nonnegative"
			snapshot.elapsed_seconds = f32(value)
		case:
			return {}, "The elapsed_seconds number is required"
		}

		picks_raw, picks_ok := fields["modifier_picks"].(json.Array)
		if !picks_ok do return {}, "The modifier_picks array is required"
		modifier_picks := make([]ModifierKind, len(picks_raw), context.allocator)
		defer {
			if err != nil do delete(modifier_picks)
		}
		for value, i in picks_raw {
			name, name_ok := value.(json.String)
			if !name_ok do return {}, fmt.tprintf("The modifier_picks['%v'] should be a string, but got: '%v'", i, value)
			kind, kind_ok := modifier_kind_from_string(name).?
			if !kind_ok do return {}, fmt.tprintf("Unexpected modifier_picks['%v']: '%v'", i, value)
			modifier_picks[i] = kind
		}
		snapshot.modifier_picks = modifier_picks

		return snapshot, nil
	}

	snapshot_encode :: proc(snapshot: Snapshot) -> (data: []byte, err: Maybe(string)) {
		modifiers := make([]string, len(snapshot.modifier_picks), context.temp_allocator)
		for kind, i in snapshot.modifier_picks {
			modifiers[i] = modifier_kind_to_string(kind)
		}

		raw := SnapshotRaw {
			difficulty      = difficulty_to_string(snapshot.difficulty),
			seed            = snapshot.seed,
			modifier_picks  = modifiers,
			score           = snapshot.score,
			lives           = snapshot.lives,
			elapsed_seconds = snapshot.elapsed_seconds,
		}

		encoded, encoded_err := json.marshal(raw, opt = {pretty = true})
		if encoded_err != nil {
			return nil, fmt.tprintf("Failed to encode snapshot: '%v'", encoded_err)
		} else {
			return encoded, nil
		}
	}

	snapshot_save_history :: proc(snapshot: Snapshot) -> Maybe(string) {
		data, data_err := snapshot_encode(snapshot)
		if data_err != nil do return data_err
		defer delete(data)

		directory := dev_path(DEV_HISTORY_DIRECTORY)
		if dir_err := os.make_directory_all(directory); dir_err != nil && !os.is_dir(directory) {
			return fmt.tprintf("Failed to create history directory: %v", os.error_string(dir_err))
		}

		now := time.now()
		year, month, day := time.date(now)
		hour, minute, second, nanosecond := time.precise_clock(now)
		path := fmt.tprintf(
			"%s/%04d-%02d-%02dT%02d-%02d-%02d.%09dZ.json",
			directory,
			year,
			int(month),
			day,
			hour,
			minute,
			second,
			nanosecond,
		)

		if write_err := os.write_entire_file(path, data); write_err != nil {
			return fmt.tprintf("Failed to save history '%v': %v", path, os.error_string(write_err))
		}

		return nil
	}
}
