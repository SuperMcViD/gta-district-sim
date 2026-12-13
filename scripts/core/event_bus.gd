extends Node

signal cash_changed(new_total: int, delta: int)
signal wanted_level_changed(level: int, heat: float)
signal mission_started(mission_id: String, title: String)
signal mission_objective_updated(mission_id: String, objective_text: String)
signal mission_completed(mission_id: String, reward: int)
signal mission_failed(mission_id: String, reason: String)
signal day_passed(day_index: int)
signal player_entered_vehicle(vehicle: Node)
signal player_exited_vehicle(vehicle: Node)
signal vehicle_prompt_changed(visible: bool, prompt_text: String)
signal notification_posted(message: String, duration: float)
signal activity_registered(module_id: String, display_name: String)
signal activity_started(module_id: String, activity_name: String)
signal activity_completed(module_id: String, activity_name: String, reward: int)
signal venue_purchased(venue_id: String, cost: int)
signal venue_upgraded(venue_id: String, new_tier: int)
signal safe_collected(venue_id: String, amount: int)
signal pause_toggled(is_paused: bool)


func notify(message: String, duration: float = 3.5) -> void:
	notification_posted.emit(message, duration)
