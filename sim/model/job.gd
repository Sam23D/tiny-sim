class_name Job
extends RefCounted
## What a worker is doing right now. Not saved: rebuilt from state on load.
##
## GATHER:  TO_TARGET -> WORKING -> (harvest) -> TO_STORAGE -> (store)
## CLEAR:   TO_TARGET -> WORKING -> (node removed) -> TO_STORAGE if it yielded anything
## FARM:    TO_TARGET (the field cell) -> WORKING -> (field advances) -> TO_STORAGE on harvest
## SUPPLY:  TO_PICKUP (storage) -> (withdraw) -> TO_TARGET (site door) -> (deliver)
## BUILD:   TO_TARGET (site door) -> WORKING -> (progress)
## HAUL:    TO_PICKUP (pile) -> (pick up) -> TO_STORAGE -> (store)
## DELIVER: TO_STORAGE -> (store)
## WANDER:  TO_TARGET -> WORKING (idle pause)
## SLEEP:   TO_TARGET (home door or camp) -> WORKING until dawn
## LEAVE:   TO_TARGET (map edge) -> (worker removed)
## CRAFT:   TO_TARGET (workplace door front) -> WORKING -> (output made) -> TO_STORAGE -> (store)
## PAVE:    [TO_PICKUP (storage, stone roads)] -> TO_TARGET (the walkway cell) -> WORKING -> (laid)
## TEND:    fill (item water): TO_PICKUP (storage) -> TO_TARGET (pen gate front) -> (trough filled)
##          collect (item = product): TO_TARGET (gate front) -> WORKING -> (collected) -> TO_STORAGE
## SHOP:    TO_PICKUP (storage) -> (withdraw) -> TO_TARGET (home door) -> (pantry stocked)   (M18)

enum Kind { GATHER, DELIVER, WANDER, CLEAR, SUPPLY, BUILD, FARM, HAUL, SLEEP, LEAVE, CRAFT, PAVE, TEND, SHOP }
enum Phase { TO_TARGET, WORKING, TO_STORAGE, TO_PICKUP }
const NO_CELL := Vector2i(-1, -1)

var kind: Kind
var phase: Phase
var node_id: int = -1
## Workplace this job belongs to; -1 for unassigned work (construction, hauling, wander).
var building_id: int = -1
## Storage square the job stores to or takes from (M16); NO_CELL when none.
var store_cell: Vector2i = NO_CELL
## Blueprint a CLEAR/SUPPLY/BUILD job serves.
var site_id: int = -1
## Field cell (FARM) or pile cell (HAUL).
var cell: Vector2i = Vector2i(-1, -1)
var item: StringName = &""
## Reserved quantity: SUPPLY = items in transit, BUILD = labour ticks pledged.
var amount: int = 0
var work_until: int = -1


static func from_event(ev: Dictionary) -> Job:
	var job := Job.new()
	job.kind = ev.kind
	job.phase = ev.phase
	job.node_id = ev.get("node_id", -1)
	job.building_id = ev.get("building_id", -1)
	job.store_cell = ev.get("store_cell", NO_CELL)
	job.site_id = ev.get("site_id", -1)
	job.cell = ev.get("cell", Vector2i(-1, -1))
	job.item = ev.get("item", &"")
	job.amount = ev.get("amount", 0)
	job.work_until = ev.get("work_until", -1)
	return job


func is_construction() -> bool:
	return kind == Kind.CLEAR or kind == Kind.SUPPLY or kind == Kind.BUILD
