class_name RecordCursor
extends RefCounted

## How far into the record somebody has read.
##
## What is worked out from the whole of history — the 年表, the list of turning
## points — is worked out once and then added to as events arrive. That is only
## right while the part already read is still there: another world, a load, or a
## compaction of the log puts something else in its place, and then it has to be
## read again from the first event. This is the one thing that knows which.

var _world: WorldState
var _read := 0
var _last_id: StringName = &""


## Whether everything read so far still stands where it was read.
func stands() -> bool:
	if _world != GameState.world or _read > HistoryLog.buffer.size():
		return false
	return _read == 0 or HistoryLog.buffer[_read - 1].event_id == _last_id


## The place of the first event not read yet.
func at() -> int:
	return _read


## Marks everything the record holds now as read — or, for a reader who had to
## stop on the way, everything before the place `upto`.
func catch_up(upto := -1) -> void:
	_world = GameState.world
	_read = HistoryLog.buffer.size() if upto < 0 else upto
	_last_id = HistoryLog.buffer[_read - 1].event_id if _read > 0 else &""


func start_over() -> void:
	_world = GameState.world
	_read = 0
	_last_id = &""
