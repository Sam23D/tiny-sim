class_name StorageComponent
extends Resource
## A storage building (M21): once built it adds `stacks` storage stacks to the town. Each works
## like a yard square (StorageSquare.CAP of one good); carriers use them from the door front.
## (The M16-retired component of the same name stored a capacity instead.)

@export var stacks: int = 6
