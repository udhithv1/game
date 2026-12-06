extends Node

# ======================================================================
# AUDIO MANAGER - procedural sound synthesis, no external files needed
# Godot 4: AudioStreamGeneratorPlayback.push_buffer() takes PackedVector2Array
# where each Vector2 is (left_sample, right_sample)
# ======================================================================

const SAMPLE_RATE := 44100


# ---- public API -------------------------------------------------------

func play_hit() -> void:
	_play(_make_hit(), 0.18)

func play_special() -> void:
	_play(_make_special(), 0.22)

func play_round_start() -> void:
	_play(_make_fanfare_start(), 0.30)

func play_round_win() -> void:
	_play(_make_fanfare_win(), 0.35)

func play_match_win() -> void:
	_play(_make_fanfare_match(), 0.40)

func play_countdown_beep(is_fight: bool) -> void:
	_play(_make_beep(880.0 if is_fight else 440.0, 0.12), 0.25)

func play_shield() -> void:
	_play(_make_shield(), 0.15)


# ---- helpers ----------------------------------------------------------

func _stereo(s: float) -> Vector2:
	return Vector2(s, s)


# ---- sound definitions -----------------------------------------------

func _make_hit() -> PackedVector2Array:
	var frames := int(SAMPLE_RATE * 0.15)
	var buf := PackedVector2Array()
	buf.resize(frames)
	for i in frames:
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 30.0)
		var s := (sin(TAU * 80.0 * t) + 0.4 * sin(TAU * 160.0 * t)) * env
		s += randf_range(-0.2, 0.2) * env
		buf[i] = _stereo(s)
	return buf


func _make_special() -> PackedVector2Array:
	var frames := int(SAMPLE_RATE * 0.35)
	var buf := PackedVector2Array()
	buf.resize(frames)
	var phase := 0.0
	for i in frames:
		var t := float(i) / SAMPLE_RATE
		var freq := 200.0 + 1400.0 * (t / 0.35)
		phase += TAU * freq / SAMPLE_RATE
		var env := sin(PI * t / 0.35)
		var s := sin(phase) * env * 0.6
		s += randf_range(-0.1, 0.1) * env * 0.4
		buf[i] = _stereo(s)
	return buf


func _make_fanfare_start() -> PackedVector2Array:
	return _chord_seq([[523.25, 0.1], [659.25, 0.1], [783.99, 0.15]], 0.08)


func _make_fanfare_win() -> PackedVector2Array:
	return _chord_seq([[523.25, 0.08], [659.25, 0.08], [783.99, 0.08], [1046.5, 0.18]], 0.06)


func _make_fanfare_match() -> PackedVector2Array:
	return _chord_seq([
		[523.25, 0.1], [659.25, 0.1], [783.99, 0.1],
		[1046.5, 0.1], [783.99, 0.08], [1046.5, 0.3]
	], 0.07)


func _make_beep(freq: float, dur: float) -> PackedVector2Array:
	var frames := int(SAMPLE_RATE * dur)
	var buf := PackedVector2Array()
	buf.resize(frames)
	for i in frames:
		var t := float(i) / SAMPLE_RATE
		var env := minf(t / 0.01, 1.0) * (1.0 - t / dur)
		buf[i] = _stereo(sin(TAU * freq * t) * env * 0.5)
	return buf


func _make_shield() -> PackedVector2Array:
	var frames := int(SAMPLE_RATE * 0.12)
	var buf := PackedVector2Array()
	buf.resize(frames)
	for i in frames:
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 25.0)
		var s := (sin(TAU * 1200.0 * t) * 0.5 + sin(TAU * 1800.0 * t) * 0.3) * env
		buf[i] = _stereo(s)
	return buf


func _chord_seq(notes: Array, gap: float) -> PackedVector2Array:
	var total_dur := 0.0
	for n in notes:
		total_dur += float(n[1]) + gap
	var total_frames := int(SAMPLE_RATE * total_dur)
	var buf := PackedVector2Array()
	buf.resize(total_frames)
	var cursor := 0
	for n in notes:
		var freq: float = float(n[0])
		var dur: float  = float(n[1])
		var note_frames := int(SAMPLE_RATE * dur)
		for j in note_frames:
			var t := float(j) / SAMPLE_RATE
			var env := minf(t / 0.01, 1.0) * exp(-t * 4.0)
			var s := (sin(TAU * freq * t) * 0.6 + sin(TAU * freq * 2.0 * t) * 0.2) * env
			var idx := cursor + j
			if idx < total_frames:
				buf[idx] = _stereo(s)
		cursor += note_frames + int(SAMPLE_RATE * gap)
	return buf


# ---- playback engine --------------------------------------------------

func _play(buf: PackedVector2Array, volume_linear: float) -> void:
	var frame_count := buf.size()
	if frame_count == 0:
		return

	var stream := AudioStreamGenerator.new()
	stream.mix_rate     = float(SAMPLE_RATE)
	stream.buffer_length = float(frame_count) / float(SAMPLE_RATE) + 0.05

	var player := AudioStreamPlayer.new()
	player.stream    = stream
	player.volume_db = linear_to_db(clampf(volume_linear, 0.001, 1.0))
	player.autoplay  = false
	add_child(player)
	player.play()

	var pb := player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb:
		pb.push_buffer(buf)

	var dur := float(frame_count) / float(SAMPLE_RATE) + 0.15
	await get_tree().create_timer(dur).timeout
	if is_instance_valid(player):
		player.queue_free()
