class_name HudController
extends CanvasLayer

## Interfaz de telemetria y controles para probar en tiempo real todos los sistemas de agua.

var player: PlayerController
var ocean: OceanSystem
var weather: WeatherController
var underwater: UnderwaterController

var _telemetry_label: Label
var _prompt_label: Label
var _oxygen_container: VBoxContainer
var _oxygen_bar: ProgressBar
var _oxygen_title: Label
var _health_bar: ProgressBar
var _crosshair: ColorRect

func _ready() -> void:
	layer = 10
	_build_ui()

## Entrega los sistemas de los que se lee la telemetria. El HUD no modifica ninguno.
func setup(p: PlayerController, o: OceanSystem, w: WeatherController, uw: UnderwaterController) -> void:
	player = p
	ocean = o
	weather = w
	underwater = uw

func _build_ui() -> void:
	# Panel superior izquierdo: Telemetria en vivo
	var left_panel := PanelContainer.new()
	left_panel.position = Vector2(14.0, 14.0)
	left_panel.add_theme_stylebox_override("panel", _make_panel_style())
	add_child(left_panel)

	_telemetry_label = Label.new()
	_telemetry_label.add_theme_font_size_override("font_size", 14)
	_telemetry_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	left_panel.add_child(_telemetry_label)

	# Panel superior derecho: Controles rapidos
	var right_panel := PanelContainer.new()
	right_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right_panel.offset_left = -335.0
	right_panel.offset_top = 14.0
	right_panel.offset_right = -14.0
	right_panel.offset_bottom = 260.0
	right_panel.add_theme_stylebox_override("panel", _make_panel_style())
	add_child(right_panel)

	var help_label := Label.new()
	help_label.add_theme_font_size_override("font_size", 13)
	help_label.add_theme_color_override("font_color", Color(0.84, 0.92, 0.98))
	help_label.text = (
		"CONTROLES\n"
		+ "WASD / Ratón : Mover y mirar (Click captura)\n"
		+ "Shift / Espacio / Ctrl : Correr / Subir / Bucear\n"
		+ "E : Subir o bajar de la balsa\n"
		+ "Q : Cambiar calidad mar (Alta / Baja / Plano)\n"
		+ "[ / ] : Bajar / subir fuerza del viento\n"
		+ "R : Clima (Despejado / Lluvia / Tormenta)\n"
		+ "B : Soltar caja flotante al agua\n"
		+ "T : Activar/desactivar respirador (600s)\n"
		+ "1-4 : Ir a Playa / Balsa / Lago / Arrecife\n"
		+ "ESC : Liberar/capturar cursor"
	)
	right_panel.add_child(help_label)

	# Reticula central sutil
	_crosshair = ColorRect.new()
	_crosshair.size = Vector2(4.0, 4.0)
	_crosshair.color = Color(1.0, 1.0, 1.0, 0.65)
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.offset_left = -2.0
	_crosshair.offset_top = -2.0
	_crosshair.offset_right = 2.0
	_crosshair.offset_bottom = 2.0
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)

	# Aviso de interaccion inferior
	_prompt_label = Label.new()
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.offset_left = -200.0
	_prompt_label.offset_right = 200.0
	_prompt_label.offset_top = -125.0
	_prompt_label.offset_bottom = -95.0
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 16)
	_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.65))
	add_child(_prompt_label)

	# Barra de oxigeno / vida bajo el agua
	_oxygen_container = VBoxContainer.new()
	_oxygen_container.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_oxygen_container.offset_left = -150.0
	_oxygen_container.offset_right = 150.0
	_oxygen_container.offset_top = -82.0
	_oxygen_container.offset_bottom = -20.0
	_oxygen_container.visible = false
	add_child(_oxygen_container)

	_oxygen_title = Label.new()
	_oxygen_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_oxygen_title.add_theme_font_size_override("font_size", 13)
	_oxygen_title.add_theme_color_override("font_color", Color(0.65, 0.92, 1.0))
	_oxygen_container.add_child(_oxygen_title)

	_oxygen_bar = ProgressBar.new()
	_oxygen_bar.min_value = 0.0
	_oxygen_bar.max_value = 100.0
	_oxygen_bar.value = 100.0
	_oxygen_bar.show_percentage = false
	_oxygen_bar.custom_minimum_size = Vector2(300.0, 14.0)
	_oxygen_container.add_child(_oxygen_bar)

	_health_bar = ProgressBar.new()
	_health_bar.min_value = 0.0
	_health_bar.max_value = 100.0
	_health_bar.value = 100.0
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(300.0, 10.0)
	_health_bar.visible = false
	_oxygen_container.add_child(_health_bar)

func _make_panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.10, 0.16, 0.72)
	sb.border_color = Color(0.32, 0.65, 0.82, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	return sb

func _process(_delta: float) -> void:
	if player == null:
		return

	var qual_name := ocean.get_quality_name() if ocean else "-"
	var wind_val := ocean.wind_speed if ocean else 0.0
	var weather_name := weather.get_weather_name() if weather else "-"
	var puddles_pct := int(roundf((weather.water_level_puddles if weather else 0.0) * 100.0))
	var cov_pct := int(roundf((underwater.screen_coverage if underwater else 0.0) * 100.0))

	_telemetry_label.text = (
		"SISTEMA DE AGUA & OCÉANO (GODOT 4)\n"
		+ "Zona: %s   |   Estado: %s\n" % [player.current_water_name, player.get_state_name()]
		+ "Nivel agua: %.2f m   |   Profundidad cámara: %.2f m (%d%%)\n" % [player.current_water_level, player.current_depth, cov_pct]
		+ "Calidad mar [Q]: %s   |   Viento: %.2fx\n" % [qual_name, wind_val]
		+ "Clima [R]: %s   |   Charcos terreno: %d%%\n" % [weather_name, puddles_pct]
		+ "Respirador [T]: %s" % ["ACTIVO (%.0fs)" % player.rebreather_air if player.use_rebreather else "Desactivado"]
	)

	if player.move_state == PlayerController.MoveState.RAFTING:
		_prompt_label.text = "[W/S] Remar   [A/D] Girar   [E] Bajar de la balsa"
		_prompt_label.visible = true
	elif player.can_interact_raft:
		_prompt_label.text = "[E] Tomar el remo de la balsa"
		_prompt_label.visible = true
	else:
		_prompt_label.visible = false

	var show_air := (underwater != null and underwater.screen_coverage > 0.35) or player.lung_air < player.max_lung_air - 0.2
	_oxygen_container.visible = show_air
	if show_air:
		if player.use_rebreather and player.rebreather_air > 0.0:
			_oxygen_title.text = "RESPIRADOR: %.0f s" % player.rebreather_air
			_oxygen_bar.value = (player.rebreather_air / player.max_rebreather_air) * 100.0
		else:
			_oxygen_title.text = "OXÍGENO PULMONAR: %.1f s" % player.lung_air
			_oxygen_bar.value = (player.lung_air / player.max_lung_air) * 100.0
		_health_bar.visible = player.is_drowning or player.health < 99.0
		_health_bar.value = player.health
