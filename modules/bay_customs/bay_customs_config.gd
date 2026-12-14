## Configurable Resource for Iron Bay Customs tuning & pricing (Resource-driven per porting spec).
class_name BayCustomsConfig
extends Resource

@export var paint_price: int = 250
@export var underglow_price: int = 400
@export var repair_price: int = 150
@export var stage1_price: int = 600
@export var stage2_price: int = 1400
@export var stage3_price: int = 2800
@export var stage_speed_mult: Array[float] = [1.0, 1.14, 1.28, 1.44]
@export var stage_grip_mult: Array[float] = [1.0, 1.10, 1.20, 1.32]
