## Configurable 24-Hour Time-of-Day Cycle Resource (ported from OpenCity lighting curves).
class_name DayNightConfig
extends Resource

@export var day_length_minutes: float = 6.0
@export var start_hour: float = 10.5
@export var dawn_hour: float = 6.0
@export var sunset_hour: float = 17.5
@export var night_hour: float = 20.0
@export var noon_sun_color: Color = Color(1.0, 0.96, 0.90)
@export var sunset_sun_color: Color = Color(1.0, 0.56, 0.28)
@export var night_moon_color: Color = Color(0.45, 0.58, 0.85)
@export var max_sun_elev_deg: float = 54.0
