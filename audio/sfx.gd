class_name Sfx
extends Node
## Sound hooks: maps sim events to cue names and plays res://audio/sfx/<cue>.ogg|.wav when the
## file exists. No sounds ship yet, so cues are only recorded (`recent`) - drop files in later.

const CUES := {
	&"BuildingCompleted": &"build", &"WorkerArrived": &"arrive", &"WorkerLeaving": &"leave",
	&"GoalCompleted": &"goal", &"TownFounded": &"win", &"TownLost": &"lose", &"DayStarted": &"dawn",
}
const DIR := "res://audio/sfx"
const VOICES := 4

@export var host: LocalHost

## Last cues requested, newest last (debug and tests).
var recent: Array[StringName] = []
var _streams: Dictionary = {}  # cue -> AudioStream or null when missing
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	var cue: StringName = CUES.get(ev.type, &"")
	if cue == &"" or (ev.type == &"WorkerArrived" and ev.tick == 0):
		return
	play(cue)


func play(cue: StringName) -> void:
	recent.append(cue)
	if recent.size() > 16:
		recent.pop_front()
	var stream := _stream(cue)
	if stream == null:
		return
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = stream
	p.play()


func _stream(cue: StringName) -> AudioStream:
	if not _streams.has(cue):
		_streams[cue] = null
		for ext in ["ogg", "wav"]:
			var path := "%s/%s.%s" % [DIR, cue, ext]
			if ResourceLoader.exists(path):
				_streams[cue] = load(path)
				break
	return _streams[cue]
