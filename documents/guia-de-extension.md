# Guía de extensión

Recetas para modificar y ampliar el proyecto, cómo llevar los sistemas a otro proyecto y limitaciones conocidas.

Los ejemplos suponen que se escriben en [main_scene.gd](../scripts/main_scene.gd), donde ya existen las variables `water_manager`, `terrain`, `ocean`, `player` y `weather`.

## Recetas

### Consultar el agua desde un script propio

Cualquier nodo que tenga una referencia al `WaterManager` puede saber si un punto está bajo el agua:

```gdscript
var info := water_manager.get_water_info(global_position)
var depth: float = info["height"] - global_position.y
if depth > 0.0:
    print("Sumergido %.1f m en %s" % [depth, info["name"]])
```

Los campos del diccionario están descritos en [Agua](agua.md#watermanager-el-punto-único-de-consulta).

### Añadir un objeto flotante

1. Crea un `BuoyancyBody` y asigna masa, densidad y sondas.
2. Añádele malla y colisión.
3. Añádelo al árbol y llama a `setup()`.

```gdscript
func _create_barrel(pos: Vector3) -> BuoyancyBody:
    var body := BuoyancyBody.new()
    body.position = pos
    body.mass = 30.0
    body.body_density = 400.0
    body.probe_radius = 0.3
    # Antes de add_child: las sondas se crean en _ready()
    body.probe_offsets = [
        Vector3(-0.3, 0.0, -0.3), Vector3(0.3, 0.0, -0.3),
        Vector3(-0.3, 0.0, 0.3), Vector3(0.3, 0.0, 0.3),
    ]

    var mesh := CylinderMesh.new()
    mesh.top_radius = 0.35
    mesh.bottom_radius = 0.35
    mesh.height = 0.9
    var mesh_instance := MeshInstance3D.new()
    mesh_instance.mesh = mesh
    body.add_child(mesh_instance)

    var shape := CylinderShape3D.new()
    shape.radius = 0.35
    shape.height = 0.9
    var collision := CollisionShape3D.new()
    collision.shape = shape
    body.add_child(collision)

    add_child(body)
    body.setup(water_manager)
    body.entered_water.connect(_on_body_splash)
    return body
```

Si el objeto se diseña como escena en el editor, usa `BuoyancyBody` como script de un `RigidBody3D` y coloca las sondas como hijos `Marker3D` con nombres que empiecen por `Probe`. Sigue haciendo falta llamar a `setup()` al instanciarlo.

Para afinar cómo flota, consulta la tabla de [ajuste](flotabilidad.md#ajuste).

### Añadir un lago

```gdscript
var pond := LakeWater.new()
pond.lake_name = "Charca"
pond.radius = 8.0
pond.wave_amp = 0.02
pond.position = Vector3(40.0, 3.0, -10.0)   # Y = nivel del agua
add_child(pond)
pond.setup(water_manager)
```

Con esto, la flotabilidad, la natación, el HUD y el postproceso submarino ya reconocen el lago. Quedan dos cosas que no son automáticas:

- **El hueco en el terreno.** `IslandTerrain.sample_height` solo excava la cuenca del lago de montaña. Un lago nuevo necesita su propio término en esa función; de lo contrario el agua quedará enterrada o flotando.
- **El material del terreno.** El shader del terreno solo conoce un lago (`lake_center`, `lake_level`, `lake_radius`). Un segundo lago no tendrá orilla de barro ni cáusticas en su fondo.

La malla del lago es un plano cuadrado de lado 2,1 × `radius`. El terreno alrededor debe quedar por encima del nivel del agua para tapar las esquinas.

### Cambiar las olas del océano

Las ondas se definen en `_base_waves`, al principio de [ocean_system.gd](../scripts/ocean_system.gd). Ese array es la única fuente: al arrancar se envía al shader, así que no hace falta tocar los valores por defecto de `wave_0`…`wave_5`.

```gdscript
# xy = dirección, z = pendiente, w = longitud de onda en metros
Vector4(0.97, 0.24, 0.22, 34.0),
```

- **Mar más grande**: sube las longitudes de onda. La amplitud crece en proporción.
- **Mar más picado**: sube las pendientes. Procura que la suma de las seis, multiplicada por el viento máximo que vayas a usar, no pase mucho de 1; por encima, las crestas se pliegan.
- **Orden**: de mayor a menor longitud. La calidad Baja usa solo las tres primeras.
- **Más de seis ondas**: requiere añadir uniforms `wave_N` y sus líneas en `vertex()` del shader, además de ampliar los recuentos en `set_quality()` y `get_effective_wave_count()`.

La dirección general del oleaje se cambia con `wind_direction_deg`, antes de añadir el océano al árbol.

### Cambiar el aspecto del agua

Los colores, la absorción, la espuma y la refracción son uniforms del shader:

```gdscript
ocean.ocean_material.set_shader_parameter("shallow_color", Color(0.10, 0.50, 0.45))
ocean.ocean_material.set_shader_parameter("absorption_coeff", Vector3(0.6, 0.15, 0.08))
```

La lista completa está en la [referencia de shaders](shaders.md). El tinte que se ve **bajo** el agua del océano es independiente: está en `WaterManager.get_water_info` (claves `tint` y `deep_tint`).

### Controlar el clima por código

```gdscript
weather.weather_state = WeatherController.WeatherState.HEAVY_RAIN
```

La lluvia y los charcos evolucionan solos hacia el nuevo estado. Para un cuarto estado de clima, añádelo al enum `WeatherState` y asígnale intensidad objetivo y velocidad de mojado en `WeatherController._process`; `cycle_weather()` asume tres estados.

### Mover al jugador

```gdscript
var y := terrain.sample_height(10.0, 5.0) + 0.35
player.teleport_to(Vector3(10.0, y, 5.0), 90.0)   # posición y rumbo en grados
```

Usar `terrain.sample_height` garantiza que aparezca sobre el suelo.

## Usar los sistemas en otro proyecto

Los scripts no dependen de `main_scene.gd`, pero sí de tres piezas de configuración del proyecto. Al copiarlos, hay que llevar también:

| Qué | Dónde está | Si falta |
| --- | --- | --- |
| Los cuatro parámetros globales de shader | `project.godot`, sección `[shader_globals]` | Los shaders no compilan |
| Filtro pasa-bajos en el bus 0, efecto 0 | `default_bus_layout.tres` | El sonido no se amortigua bajo el agua |
| Capas de física 1 a 4 | `project.godot`, sección `[layer_names]` | Solo se pierden los nombres; los scripts usan los valores numéricos |

Orden mínimo para tener un océano con objetos flotantes:

```gdscript
var water_manager := WaterManager.new()
add_child(water_manager)

var ocean := OceanSystem.new()
add_child(ocean)
ocean.setup(water_manager, null, camera)   # sin terreno: mar abierto, sin calma de costa

var crate := BuoyancyBody.new()
# ... malla, colisión y sondas ...
add_child(crate)
crate.setup(water_manager)
```

`OceanSystem.setup` admite `null` como terreno. `UnderwaterController`, `WeatherController` y `PlayerController` son opcionales y se añaden igual: crear, añadir al árbol y llamar a `setup()`.

## Comprobación sin ventana

Los scripts detectan el modo *headless* (no capturan el ratón ni crean el generador de audio), así que el proyecto puede arrancarse sin ventana para comprobar que carga sin errores de script:

```sh
godot --headless --path . --quit-after 120
```

## Generar los releases

[export_presets.cfg](../export_presets.cfg) define dos presets: `Windows Desktop` y `Web`. Hacen falta las plantillas de exportación de la misma versión de Godot (en el editor: **Editor → Gestionar plantillas de exportación**).

Desde el editor: **Proyecto → Exportar**, elegir el preset y pulsar **Exportar proyecto**.

Desde la línea de comandos, en la carpeta del proyecto:

```sh
godot --headless --path . --export-release "Windows Desktop" releases/windows/GodotWater.exe
godot --headless --path . --export-release "Web" releases/web/index.html
```

| Preset | Salida | Notas |
| --- | --- | --- |
| `Windows Desktop` | `releases/windows/GodotWater.exe` | Un único ejecutable de 64 bits con los datos del juego incrustados. No está firmado, así que Windows SmartScreen puede avisar la primera vez |
| `Web` | `releases/web/` (`index.html` y sus archivos) | Compilación de un solo hilo: funciona en cualquier alojamiento estático sin cabeceras especiales |

La carpeta `releases/` contiene un archivo `.gdignore` para que Godot no intente importar su contenido, y los presets la excluyen del paquete junto con `documents/`.

### Particularidades de la versión web

- **Hay que servirla por HTTP.** Abrir `index.html` con doble clic no funciona. Para probar en local basta cualquier servidor estático, por ejemplo `npx http-server releases/web`.
- **Usa el renderizador Compatibility (WebGL 2)**, no Forward+. Godot lo selecciona solo en la web. No hay SSR, así que el aspecto no es idéntico al de escritorio.
- **`Ctrl` + `W` cierra la pestaña del navegador.** Para bucear hacia abajo en la web conviene usar `C` en lugar de `Ctrl`.
- **El cursor se captura con el primer clic**, no al arrancar: los navegadores exigen un gesto del usuario.
- **Aviso de audio en la consola.** Al arrancar aparece `OceanAmbientAudio is trying to play a sample from a stream that cannot be sampled`. Es inofensivo: en la web Godot intenta reproducir los sonidos como muestras, el generador procedural no lo admite y se reproduce por la vía normal. Se elimina indicando el modo en `UnderwaterController._setup_audio()`: `_audio_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM`.

## Limitaciones conocidas

Comportamientos del código actual que conviene conocer antes de construir encima.

### Océano

- **`wave_speed` no se puede cambiar en ejecución.** La física lee el valor nuevo de inmediato, pero el shader conserva el del arranque, y las olas dibujadas dejan de coincidir con las que mueven los objetos. Si se necesita, hay que actualizar también el uniform: `ocean.ocean_material.set_shader_parameter("wave_speed", valor)`.
- **`wind_direction_deg` solo se aplica al arrancar.** Cambiarlo después no tiene efecto, ni en la imagen ni en la física.
- **La atenuación por distancia solo existe en el shader.** Los objetos flotantes a más de 140 m de la cámara se mueven con olas más altas que las dibujadas.
- **La malla tiene un alcance finito**: unos 198 m desde la cámara en calidad Alta, 273 m en Baja y 367 m en Plano. Más allá no hay geometría de agua; el horizonte lo cubren la niebla y los tonos azules del cielo procedural.
- **Coste de las consultas.** `get_water_info` calcula siempre la normal, que cuesta cuatro consultas de altura adicionales. Ver [Agua](agua.md#coste).

### Lagos y terreno

- El shader del terreno solo admite un lago.
- La malla del lago es cuadrada y depende de que el terreno tape sus esquinas.
- Los pinos, las rocas y las algas no tienen colisión.
- Los volúmenes `Area3D` de agua (`OceanVolume`, `LakeVolume`) existen pero ningún script los consulta.

### Jugador

- **El respirador no se recarga** una vez gastado.
- **Las teclas están fijadas en el código.** No hay acciones en el `InputMap`, remapeo ni soporte de mando.
- **La salpicadura del jugador tiene siempre la intensidad mínima.** `PlayerController` emite una intensidad ya normalizada (de 0,7 a 2,0), pero `main_scene._on_body_splash` la trata como una velocidad y la divide entre 5, con lo que siempre queda en el mínimo de 0,6. Los objetos flotantes sí emiten velocidad y salpican en proporción.

### Render

- Los objetos transparentes sumergidos (partículas de estela, burbujas) no aparecen en la refracción de la superficie, porque la textura de pantalla de Godot solo contiene geometría opaca.
- El proyecto está configurado para el renderizador Forward+.
