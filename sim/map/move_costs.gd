class_name MoveCosts
## Cost to step into a cell, in move points. A worker gains 100 points per tick, so 100 = one
## tick per cell (grass, today's speed). 0 = solid. Node and walkway costs live in their defs.

const GRASS := 100
## A painted field: tilled soil, or soil with a crop on it (seed to withered).
const FIELD_TILLED := 110
const FIELD_CROP := 140
## The cheapest surface (stone road). Nav weights are cost / FASTEST, so every weight is >= 1
## and the octile heuristic never overestimates: A* returns the fastest route.
const FASTEST := 60
## Points gained per tick.
const PER_TICK := 100
## Steps a worker may take in one tick, however much it has banked.
const MAX_STEPS_PER_TICK := 2


## "1.7x" style label for UI.
static func speed_label(cost: int) -> String:
	if cost <= 0:
		return "blocked"
	return "%sx" % String.num(float(PER_TICK) / cost, 1).trim_suffix(".0")
