class_name WorkerPanel
extends PanelContainer
## Details for the selected worker: job, workplace, carrying, home and needs. Read-only.

@export var host: LocalHost
@export var tools: ToolController

var _dirty := false

@onready var _title: Label = %Title
@onready var _job: Label = %Job
@onready var _work: Label = %Work
@onready var _carry: Label = %Carry
@onready var _home: Label = %Home
@onready var _needs: Label = %Needs
@onready var _mood: Label = %Mood


func _ready() -> void:
	visible = false
	tools.worker_selected.connect(func(_id: int) -> void: _dirty = true)
	MenuChrome.add_close_button(_title, func() -> void: tools.select_worker(-1))
	host.event_emitted.connect(func(_ev: Dictionary) -> void: _dirty = true)


func _process(_delta: float) -> void:
	if _dirty:
		_dirty = false
		_refresh()


func _refresh() -> void:
	var world := host.world
	var w: Worker = world.workers.get(tools.selected_worker_id) if world != null else null
	visible = w != null
	if w == null:
		return
	_title.text = w.name
	_job.text = job_text(world, w)
	var workplace: Building = world.buildings.get(w.assignment)
	_work.text = work_text(world, w)
	_carry.text = "Carrying %s %d" % [Defs.item(w.carry_item).display_name, w.carry_qty] if w.carry_qty > 0 else ""
	_carry.visible = _carry.text != ""
	if w.home >= 0:
		_home.text = "Home: %s" % (world.buildings[w.home] as Building).def().display_name
		_home.theme_type_variation = &"Label"
	else:
		_home.text = "Homeless: sleeps in the camp"
		_home.theme_type_variation = &"LabelWarn"
	_needs.text = needs_text(w)
	_needs.theme_type_variation = &"LabelWarn" if w.hunger_days > 0 or w.thirst_days > 0 else &"Label"
	_mood.text = mood_text(w)
	_mood.theme_type_variation = &"LabelWarn" if w.mood < HouseNeeds.LEAVE_BELOW else &"Label"


## "Works at Forager's Hut", "Works at Forager's Hut: helping out, nothing to do there" (M25),
## "Unassigned".
static func work_text(world: WorldState, w: Worker) -> String:
	var workplace: Building = world.buildings.get(w.assignment)
	if workplace == null:
		return "Unassigned"
	var text := "Works at %s" % workplace.def().display_name
	if JobSystem.is_helping(w):
		text += ": helping out, nothing to do there"
	return text


## "Fed, watered" / "Thirsty" / "Hungry, thirsty".
static func needs_text(w: Worker) -> String:
	if w.hunger_days > 0 and w.thirst_days > 0:
		return "Hungry, thirsty"
	if w.hunger_days > 0:
		return "Hungry"
	if w.thirst_days > 0:
		return "Thirsty"
	return "Fed, watered"


## "Mood 70: fed +10, own bed +10, warm +10", plus "Leaves in 2 days" while below 30 (M18).
static func mood_text(w: Worker) -> String:
	var bits := PackedStringArray()
	for p: Array in w.mood_parts:
		bits.append("%s %+d" % [String(HouseNeeds.LABELS.get(p[0], String(p[0]))).to_lower(), int(p[1])])
	var text := "Mood %d" % w.mood
	if not bits.is_empty():
		text += ": " + ", ".join(bits)
	if w.mood < HouseNeeds.LEAVE_BELOW:
		var left := maxi(HouseNeeds.LEAVE_DAYS - w.low_mood_days, 1)
		text += "\nUnhappy: leaves in %d day%s" % [left, "" if left == 1 else "s"]
	return text


static func job_text(world: WorldState, w: Worker) -> String:
	if w.leaving:
		return "Leaving the hamlet"
	var job := w.job
	if job == null:
		return "Idle"
	var site: Building = world.buildings.get(job.site_id)
	var place: Building = world.buildings.get(job.building_id)
	match job.kind:
		Job.Kind.GATHER:
			return "Gathering" if place == null else "Gathering for the %s" % place.def().display_name
		Job.Kind.FARM:
			return "Tending fields"
		Job.Kind.CLEAR:
			return "Clearing a building site"
		Job.Kind.SUPPLY:
			return "Bringing %s to a site" % Defs.item(job.item).display_name.to_lower()
		Job.Kind.BUILD:
			return "Building" if site == null else "Building a %s" % site.def().display_name
		Job.Kind.HAUL:
			return "Hauling a pile"
		Job.Kind.DELIVER:
			return "Storing goods"
		Job.Kind.SLEEP:
			return "Sleeping" if job.phase == Job.Phase.WORKING else "Going to bed"
		Job.Kind.LEAVE:
			return "Leaving the hamlet"
		Job.Kind.CRAFT:
			var recipe := place.def().get_component(RecipeComponent) as RecipeComponent if place != null else null
			if recipe == null:
				return "Working"
			return "Drawing water" if recipe.output == &"water" else "Making %s" % Defs.item(recipe.output).display_name.to_lower()
		Job.Kind.SHOP:
			return "Fetching %s for home" % Defs.item(job.item).display_name.to_lower()
		Job.Kind.TEND:
			if job.item == &"water":
				return "Filling the trough"
			return "Collecting %s" % ("eggs" if job.item == &"egg" else Defs.item(job.item).display_name.to_lower())
	return "Idle"
