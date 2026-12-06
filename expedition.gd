extends Node2D
## Scene controller: translates InputMap actions into SimCommand snapshots,
## advances the rendering-independent ExpeditionSim on physics ticks, and
## routes simulation events to world visuals, HUD and synthesized audio.

@export var initial_seed: int = GameRules.DEFAULT_SEED

var sim: ExpeditionSim

@onready var ship_body: CharacterBody2D = $Ship
@onready var camera: Camera2D = $Camera
@onready var world_view: CavernView = $WorldView
@onready var hud: HUD = $Interface/HUD
@onready var audio: SynthAudio = $Audio

func _ready() -> void:
	InputSetup.ensure_actions()
	if not GameRules.engine_matches_pin():
		push_warning(
			"Deepreach deterministic baseline is pinned to %s; running on %s" % [
				GameRules.ENGINE_PIN, GameRules.engine_string()
			]
		)
	sim = ExpeditionSim.new()
	sim.event_emitted.connect(_on_sim_event)
	_start_seed(initial_seed)

func _start_seed(seed_value: int) -> void:
	sim.start_new(seed_value)
	world_view.clear_transients()
	world_view.bind_simulation(sim)
	hud.bind_simulation(sim)
	ship_body.position = sim.ship_position
	ship_body.velocity = Vector2.ZERO
	camera.position = sim.ship_position
	camera.reset_smoothing()
	audio.set_cutter_active(false)
	hud.push_toast("Relay Dock online · seed %d" % seed_value, HUD.MINT, 3.0)

func _physics_process(delta: float) -> void:
	if sim == null:
		return
	if Input.is_action_just_pressed("mute_audio"):
		audio.set_muted(not audio.muted)
		hud.muted = audio.muted
		hud.push_toast("Audio muted" if audio.muted else "Audio enabled", HUD.TEXT_DIM, 1.6)
	if Input.is_action_just_pressed("retry"):
		_start_seed(sim.seed_value)
		return
	if Input.is_action_just_pressed("new_run"):
		_start_seed(sim.seed_value + 1)
		return
	if Input.is_action_just_pressed("pause_run") and sim.run_state == ExpeditionSim.RunState.ACTIVE:
		sim.set_paused(not sim.paused)
		audio.play(&"ui", -6.0)

	if not sim.paused and sim.run_state == ExpeditionSim.RunState.ACTIVE:
		var command := InputSetup.read_command()
		sim.advance_frame(delta, command)

	# Mirror the deterministic grid-resolved motion onto the scene body.
	ship_body.position = sim.ship_position
	ship_body.velocity = sim.ship_velocity
	audio.set_cutter_active(
		sim.cutter_active and not sim.paused and sim.run_state == ExpeditionSim.RunState.ACTIVE
	)

func _process(_delta: float) -> void:
	if sim == null:
		return
	var lookahead := sim.heading * 26.0 + sim.ship_velocity * 0.16
	camera.position = sim.ship_position + lookahead

func _on_sim_event(event: Dictionary) -> void:
	var type: StringName = event["type"]
	var message: String = event["message"]
	match type:
		&"pickup":
			audio.play(&"pickup")
			var full := bool(event.get("now_full", false))
			hud.push_toast(message, HUD.AMBER if full else HUD.PINK, 3.4 if full else 2.6)
			world_view.ring_at(sim.ship_position, HUD.PINK, 38.0)
			world_view.burst_at(sim.ship_position, HUD.PINK, 10, 60.0)
		&"hold_full", &"loadout_denied":
			audio.play(&"hold_full")
			hud.push_toast(message, HUD.AMBER)
		&"deliver":
			audio.play(&"deliver")
			hud.push_toast(message, HUD.MINT, 3.6)
			var dock_pos := sim.grid.center(sim.layout.dock)
			world_view.ring_at(dock_pos, HUD.MINT, 70.0)
			world_view.burst_at(dock_pos, HUD.MINT, 18, 85.0)
		&"wall_cut":
			audio.play(&"wall_cut", -4.0)
			var cell: Vector2i = event["cell"]
			world_view.burst_at(sim.grid.center(cell), HUD.AMBER, 14, 110.0)
			hud.push_toast(message, HUD.TEXT_DIM, 1.6)
		&"loadout_changed":
			audio.play(&"loadout")
			hud.push_toast(message, sim.current_ship().accent)
		&"gas_warning":
			audio.play(&"warning", -4.0)
			hud.push_toast(message, HUD.CORAL, 2.8)
		&"victory":
			audio.play(&"victory")
			world_view.ring_at(sim.ship_position, HUD.MINT, 120.0)
			world_view.burst_at(sim.ship_position, HUD.MINT, 32, 140.0)
		&"defeat":
			audio.play(&"defeat")
			world_view.burst_at(sim.ship_position, HUD.CORAL, 36, 150.0)
		&"dock_ready", &"no_target":
			audio.play(&"denied", -8.0)
			hud.push_toast(message, HUD.TEXT_DIM, 2.0)
		&"cutter_blocked":
			hud.push_toast(message, HUD.TEXT_DIM, 1.8)
