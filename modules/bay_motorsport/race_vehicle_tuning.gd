## Configurable Drift, Suspension & Motorcycle Lean Physics Resource.
## Ported from Sunset City drift curves + GTA7 pure simulation/render decoupling into Godot 4 Resource format.
class_name RaceVehicleTuning
extends Resource

@export var max_speed_mps: float = 52.0
@export var accel_rate: float = 32.0
@export var brake_rate: float = 42.0
@export var turbo_multiplier: float = 1.38
@export var steer_rate_rad: float = 2.45
@export var lateral_grip: float = 9.5
@export var handbrake_drift_grip: float = 2.4
@export var counter_steer_damping: float = 5.5
@export var max_bike_lean_deg: float = 36.0
@export var suspension_pitch_scale: float = 0.06
