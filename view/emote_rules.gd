class_name EmoteRules
## Which emote a villager shows and when (M22). Pure and read-only: events and state in, emote
## ids out. Everything comes from events and state the sim already has; emotes never change
## the game. See EmoteLayer for timing and display.

## Highest first: a higher emote replaces a lower one that is showing.
const PRIORITY: Array[StringName] = [&"leaving", &"thirsty", &"hungry", &"camp", &"cold", &"angry",
	&"sad", &"dropped", &"nothing", &"idle", &"home", &"happy", &"goal"]
## Shown under the "Problems" setting.
const PROBLEMS := {&"leaving": true, &"thirsty": true, &"hungry": true, &"camp": true, &"cold": true,
	&"angry": true, &"sad": true, &"dropped": true, &"nothing": true, &"idle": true}
## Dawn causes, from the mood parts, in priority order (the homeless part shows at night as zz).
const DAWN_CAUSES: Array[StringName] = [&"thirsty", &"hungry", &"cold"]


static func rank(id: StringName) -> int:
	return PRIORITY.find(id)


## Pops an event asks for: [[worker_id, [emote, ...]], ...]. A dawn mood can ask for two in a row
## (the cause, then a face).
static func for_event(world: WorldState, ev: Dictionary) -> Array:
	var out := []
	match ev.type:
		&"WorkerMood":
			var seq := dawn(ev.parts, int(ev.mood), int(ev.low_days))
			if not seq.is_empty():
				out.append([int(ev.worker_id), seq])
		&"WorkerLeaving":
			out.append([int(ev.worker_id), [&"leaving"]])
		&"ItemsDropped":
			var w: Worker = world.workers.get(int(ev.get("worker_id", -1)))
			if w != null and not w.leaving:
				out.append([w.id, [&"dropped"]])
		&"WorkplaceIdle":
			var b: Building = world.buildings.get(int(ev.building_id))
			if b != null:
				for wid: int in b.workers:
					out.append([wid, [&"nothing"]])
		&"HomeAssigned":
			out.append([int(ev.worker_id), [&"home"]])
		&"GoalCompleted":
			var town: Town = world.towns.get(int(ev.town_id))
			if town != null:
				for wid: int in town.worker_ids:
					out.append([wid, [&"goal"]])
	return out


## What a villager says at dawn: the worst need (if any), then a face only when it matters.
static func dawn(parts: Array, mood: int, low_days: int) -> Array[StringName]:
	var out: Array[StringName] = []
	if low_days >= HouseNeeds.LEAVE_DAYS:
		return out  # leaving this dawn: the broken heart says it
	var have := {}
	for p: Array in parts:
		have[StringName(p[0])] = true
	for cause in DAWN_CAUSES:
		if have.has(cause):
			out.append(cause)
			break
	if mood < HouseNeeds.LEAVE_BELOW:
		out.append(&"angry" if low_days == HouseNeeds.LEAVE_DAYS - 1 else &"sad")
	elif mood >= HouseNeeds.BONUS_AT:
		out.append(&"happy")
	return out


## An ongoing state worth repeating every few seconds, or &"".
static func for_state(world: WorldState, w: Worker) -> StringName:
	if w.leaving:
		return &"leaving"
	var job := w.job
	if job == null:
		return &""
	if job.kind == Job.Kind.SLEEP and job.phase == Job.Phase.WORKING and w.home < 0:
		return &"camp"
	if job.kind != Job.Kind.WANDER:
		return &""
	if w.assignment >= 0:
		var b: Building = world.buildings.get(w.assignment)
		return &"nothing" if b != null and b.is_complete() and not JobSystem.has_work(world, b) else &""
	return &"idle" if no_work_anywhere(world, world.towns[w.town_id]) else &""


## Nothing for an unassigned villager to do: no open slot, nothing to build, pave or haul.
static func no_work_anywhere(world: WorldState, town: Town) -> bool:
	if town.blueprint_count(world) > 0 or not world.piles.is_empty():
		return false
	for bid: int in town.job_order:
		var b: Building = world.buildings[bid]
		if b.workers.size() < b.open_slots():
			return false
	for wk: Walkway in world.walkways.values():
		if not wk.built and wk.town_id == town.id:
			return false
	return true


## Hidden villagers (asleep in a house) never show a bubble.
static func visible(w: Worker) -> bool:
	return not SleepSystem.is_indoors(w)
