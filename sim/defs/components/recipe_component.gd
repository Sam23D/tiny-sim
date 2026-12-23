class_name RecipeComponent
extends Resource
## Assigned workers make `output_qty` x `output` every `work_ticks` at the building's door, then
## carry it to storage. Only input-free recipes (the well) are supported so far: `inputs` must
## stay empty until workshops fetch them.
@export var inputs: Dictionary = {}  # StringName item -> int per batch (unused yet)
@export var output: StringName
@export var output_qty: int = 1
@export var work_ticks: int = 20
## Stop making more once the town holds this much `output` per villager (0 = no limit), so a
## cheap good doesn't fill every storage square.
@export var keep_per_head: int = 0
## Lower bound for that reserve, for tiny towns.
@export var keep_min: int = 0
