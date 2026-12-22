class_name AnimalPenComponent
extends Resource
## A fenced pen for one kind of animal (M11). The finished pen gets `starting` animals; they
## drink from the trough at dawn, put their product in the nest and breed up to `capacity`.
## The assigned rancher fills the trough from storage and carries the nest to storage.

@export var animal: StringName  # AnimalDef id
@export var capacity: int = 6
@export var starting: int = 2
## Water the trough holds.
@export var trough_capacity: int = 12
## Products waiting for the rancher; production past this is lost.
@export var nest_capacity: int = 12
## Ticks to gather the nest at the gate.
@export var collect_ticks: int = 8
## Trough art (2 cells, left/right) drawn on the pen's top inner row: empty, then filled.
@export var trough_atlas: Array[Vector2i] = []
@export var trough_full_atlas: Array[Vector2i] = []
