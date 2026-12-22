class_name Job
extends RefCounted
## What a worker is doing right now. Not saved: rebuilt from state on load.
##
## GATHER:  TO_TARGET -> WORKING -> (harvest) -> TO_STORAGE -> (store) -> ended
## DELIVER: TO_STORAGE -> (store) -> ended
## WANDER:  TO_TARGET -> WORKING (idle pause) -> ended

enum Kind { GATHER, DELIVER, WANDER }
enum Phase { TO_TARGET, WORKING, TO_STORAGE }

var kind: Kind
var phase: Phase
var node_id: int = -1
## Workplace this job belongs to; -1 for unassigned work (camp wander, orphan delivery).
var building_id: int = -1
var storage_id: int = -1
var work_until: int = -1


static func from_event(ev: Dictionary) -> Job:
	var job := Job.new()
	job.kind = ev.kind
	job.phase = ev.phase
	job.node_id = ev.node_id
	job.building_id = ev.building_id
	job.storage_id = ev.storage_id
	job.work_until = ev.work_until
	return job
