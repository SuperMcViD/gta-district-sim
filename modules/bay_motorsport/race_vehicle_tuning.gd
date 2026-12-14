## Configurable Drift, Suspension & Motorcycle Lean Physics Resource.
## Ported from GTA7 VehicleModel.ts (exponential grip bleed, rolling/air drag, saturated crash damage)
## + Sunset City drift curves into idiomatic Godot 4 Resource format.
class_name RaceVehicleTuning
extends Resource

@export var max_speed_mps: float = 54.0
@export var accel_rate: float = 34.0
@export var brake_rate: float = 44.0
@export var turbo_multiplier: float = 1.38
@export var steer_rate_rad: float = 2.55
@export var lateral_grip: float = 10.5
@export var handbrake_drift_grip: float = 2.2
@export var counter_steer_damping: float = 6.0
@export var rolling_drag: float = 5.5
@export var air_drag: float = 0.0085
@export var handbrake_drag: float = 9.0
@export var impact_free_speed: float = 12.0
@export var impact_max_damage: float = 30.0
@export var max_bike_lean_deg: float = 36.0
@export var suspension_pitch_scale: float = 0.06
