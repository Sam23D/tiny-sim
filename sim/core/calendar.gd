class_name Calendar
## Seasons (M24): a year is 4 months of DAYS_PER_MONTH days: spring, summer, autumn, winter.
## Everything is derived from `world.day` (day 1 = the first day of spring), so saves carry no
## calendar state. Pure and static.

const DAYS_PER_MONTH := 7
const SEASONS: Array[StringName] = [&"spring", &"summer", &"autumn", &"winter"]
const NAMES := {&"spring": "Spring", &"summer": "Summer", &"autumn": "Autumn", &"winter": "Winter"}
const DAYS_PER_YEAR := DAYS_PER_MONTH * 4

## Off (tests that check other rules on long runs): it's always summer, and no season starts.
static var enabled := true


static func season(day: int) -> StringName:
	if not enabled:
		return &"summer"
	return SEASONS[posmod(day - 1, DAYS_PER_YEAR) / DAYS_PER_MONTH]


static func season_name(day: int) -> String:
	return NAMES[season(day)]


## 1..DAYS_PER_MONTH: which day of its season `day` is.
static func day_of_season(day: int) -> int:
	return posmod(day - 1, DAYS_PER_MONTH) + 1


## 1, 2, ...: day 1-28 is year 1.
static func year(day: int) -> int:
	return (day - 1) / DAYS_PER_YEAR + 1


static func is_winter(day: int) -> bool:
	return season(day) == &"winter"


## True on the first day of a season after the very first day (the dawn a SeasonStarted fires).
static func season_starts(day: int) -> bool:
	return enabled and day > 1 and day_of_season(day) == 1


## Days from `day` until the next first day of `which` (0 when `day` is that first day). -1 off.
static func days_until(day: int, which: StringName) -> int:
	if not enabled:
		return -1
	var first := SEASONS.find(which) * DAYS_PER_MONTH  # 0-based day of the year
	return posmod(first - posmod(day - 1, DAYS_PER_YEAR), DAYS_PER_YEAR)


## Dawns that count for growth between `from_day` and `to_day`: non-winter days d with
## from_day < d <= to_day (M26: nothing grows on a winter dawn). Without winters it's to - from.
static func growing_days(from_day: int, to_day: int) -> int:
	var n := 0
	for d in range(from_day + 1, to_day + 1):
		if not is_winter(d):
			n += 1
	return n
