# Arquitectura

Cómo está organizado el proyecto, en qué orden arranca y cómo se comunican los sistemas. Para el detalle de cada sistema, consulta los documentos enlazados desde el [README](../README.md#documentación-técnica).

## Idea general

La escena [main.tscn](../scenes/main.tscn) contiene un único nodo con el script [main_scene.gd](../scripts/main_scene.gd). Ese script crea por código todo lo demás: luz, cielo, terreno, océano, lago, balsa, objetos flotantes, jugador, efectos e interfaz. No hay nada que editar en el inspector de la escena; los valores se cambian en los scripts.

Dos convenciones se repiten en todos los sistemas:

- **`_ready()` construye, `setup()` conecta.** Cada nodo crea su propia geometría, materiales y colisiones en `_ready()`, sin depender de nadie. Después, `main_scene.gd` le pasa las referencias que necesita llamando a `setup(...)`. Un nodo al que no se le llama `setup()` existe pero no hace nada: por ejemplo, un `BuoyancyBody` sin `WaterManager` simplemente cae.
- **Toda consulta sobre el agua pasa por `WaterManager`.** Ni el jugador ni los objetos flotantes saben si están en el océano o en un lago: preguntan la altura y la normal del agua en un punto y el gestor decide qué cuerpo de agua responde.

## Árbol de nodos en ejecución

```
Main (Node3D)                         main_scene.gd
├── Sun (DirectionalLight3D)
├── WorldEnvironment                  cielo procedural, niebla, SSR, tonemap ACES
├── WaterManager (Node)               water_manager.gd
├── IslandTerrain (StaticBody3D)      island_terrain.gd
│   ├── TerrainMesh
│   ├── TerrainCollision              trimesh generado desde la malla
│   └── Scenery                       pinos, rocas, algas y WoodenPier (StaticBody3D)
├── OceanSystem (Node3D)              ocean_system.gd
│   ├── OceanClipmapMesh              se recentra en la cámara cada frame
│   └── OceanVolume (Area3D)
├── MountainLake (Node3D)             lake_water.gd
│   ├── LakeMesh
│   └── LakeVolume (Area3D)
├── WoodenRaft (RigidBody3D)          raft_controller.gd (hereda de BuoyancyBody)
│   ├── Probe_0 … Probe_5             sondas de flotación
│   ├── DriverSeat (Marker3D)         donde se coloca el jugador al pilotar
│   ├── OarPivot                      remo animado
│   └── FoamWake (GPUParticles3D)     estela
├── FloatingCrate ×4, FloatingLog ×2, SeaBuoy ×2   buoyancy_body.gd
├── Player (CharacterBody3D)          player_controller.gd
│   ├── BodyCollision                 cápsula de 1,75 m
│   └── Head
│       └── PlayerCamera (Camera3D)
│           ├── DiveLight (SpotLight3D)
│           └── UnderwaterBubbles     añadido por UnderwaterController
├── UnderwaterController (CanvasLayer, capa 5)   underwater_controller.gd
│   ├── UnderwaterPostRect (ColorRect)           postproceso a pantalla completa
│   └── OceanAmbientAudio (AudioStreamPlayer)
├── WeatherController (Node3D)        weather_controller.gd
│   └── RainParticles
└── HudController (CanvasLayer, capa 10)         hud_controller.gd
```

Las salpicaduras (`WaterSplash`) y las cajas lanzadas con `B` se añaden como hijos de `Main` y se eliminan solas.

## Orden de arranque

`main_scene.gd` ejecuta cuatro pasos en `_ready()`:

| Paso | Función | Qué crea |
| --- | --- | --- |
| 1 | `_setup_environment()` | Sol y `WorldEnvironment` |
| 2 | `_setup_world()` | `WaterManager`, terreno, océano, lago y balsa. El lago y la balsa reciben su `setup()` aquí |
| 3 | `_setup_floating_props()` | Cajas, troncos y boyas |
| 4 | `_setup_player_and_fx()` | Jugador, controlador submarino, clima y HUD. Aquí se llama a `ocean.setup()` |

El orden importa en dos puntos:

- El terreno se crea **antes** que el lago, porque la posición del lago sale de `terrain.lake_center` y `terrain.lake_level`.
- `ocean.setup()` se llama en el paso 4 y no en el 2, porque necesita la cámara del jugador para que la malla la siga. Hasta entonces el océano ya es visible, pero no está registrado en el `WaterManager`.

## Dependencias entre sistemas

Lo que cada sistema recibe en su `setup()`:

| Sistema | Recibe | Para qué |
| --- | --- | --- |
| `OceanSystem` | `WaterManager`, `IslandTerrain`, `Camera3D` | Tiempo común de las olas, calma de olas cerca de la costa, seguimiento de la cámara |
| `LakeWater` | `WaterManager` | Registrarse como lago y leer el tiempo común |
| `BuoyancyBody` / `RaftController` | `WaterManager` | Consultar el agua bajo cada sonda |
| `PlayerController` | `WaterManager`, `RaftController`, `UnderwaterController` | Estado de natación, pilotaje, saber si la cabeza está sumergida |
| `UnderwaterController` | `WaterManager`, `Camera3D` | Nivel del agua frente a la cámara |
| `WeatherController` | `PlayerController`, sol, `WorldEnvironment`, `UnderwaterController` | La lluvia sigue al jugador, oscurece el sol y la niebla, y se oculta bajo el agua |
| `HudController` | Jugador, océano, clima, controlador submarino | Solo lectura para mostrar telemetría |

`IslandTerrain` y `WaterManager` no dependen de nadie. `SplashFX` es una función estática sin estado.

### Señales

| Señal | Emisor | Cuándo | Receptor |
| --- | --- | --- | --- |
| `entered_water(impact_pos, impact_speed)` | `BuoyancyBody` | El cuerpo entra al agua a más de 2,2 m/s | `main_scene._on_body_splash` |
| `splash_triggered(world_pos, intensity)` | `PlayerController` | El jugador entra al agua con velocidad vertical mayor de 2,2 m/s | `main_scene._on_body_splash` |

Ambas terminan en `SplashFX.spawn_splash()`. Las boyas no conectan la señal, así que no salpican.

## Flujo por frame

En `_process` (cada frame dibujado):

1. `WaterManager` avanza `water_time` y lo publica como parámetro global de shader.
2. `OceanSystem` recentra la malla del océano bajo la cámara.
3. `UnderwaterController` calcula qué fracción de la pantalla está bajo el agua y actualiza postproceso, burbujas y audio.
4. `WeatherController` actualiza la lluvia y publica `rain_amount` y `water_flood_level`.
5. `HudController` refresca los textos.

En `_physics_process` (paso fijo de física):

1. Cada `BuoyancyBody` consulta el agua en cada sonda y aplica fuerzas.
2. `PlayerController` consulta el agua, decide su estado de movimiento, actualiza el oxígeno y se mueve.

Las olas que se ven y las que empujan a los objetos coinciden porque ambas usan el mismo reloj: `WaterManager.water_time` en CPU y el global `water_time` en los shaders.

## Parámetros globales de shader

Declarados en [project.godot](../project.godot), sección `[shader_globals]`. Son el canal por el que los scripts hablan con todos los shaders a la vez.

| Global | Tipo | Lo escribe | Lo leen | Significado |
| --- | --- | --- | --- | --- |
| `water_time` | `float` | `WaterManager._process` | Océano, lago, terreno | Segundos desde el arranque; reloj de olas, cáusticas y ondas de gotas |
| `water_ocean_level` | `float` | `WaterManager.register_ocean` | Terreno | Altura del nivel del mar, para la franja húmeda de playa y las cáusticas |
| `rain_amount` | `float` | `WeatherController` | Océano, lago, terreno | Intensidad de lluvia de 0 a 1 |
| `water_flood_level` | `vec2` | `WeatherController` | Terreno | `x` = humedad general del suelo, `y` = nivel de los charcos (ambos de 0 a 1) |

## Capas de física

Nombres definidos en `project.godot`. En el código se asignan con su valor de máscara de bits.

| Capa | Nombre | Valor | Quién está en ella | Con qué colisiona |
| --- | --- | --- | --- | --- |
| 1 | World | 1 | Terreno, muelle | Nada (es estático) |
| 2 | Player | 2 | Jugador | World y Buoyant |
| 3 | Buoyant | 4 | Cajas, troncos, boyas, balsa | World, Player y Buoyant |
| 4 | Water | 8 | `OceanVolume`, `LakeVolume` | Nada |

Detalles a tener en cuenta:

- Mientras pilota la balsa, el jugador sale de la capa Player y deja de colisionar con Buoyant, para no empujar la balsa en la que va sentado.
- Los volúmenes de la capa Water **no los usa ningún script**. La detección de agua es analítica (se compara la altura de un punto con la altura del agua), no por solapamiento de áreas. Los volúmenes están disponibles para lógica futura que necesite detección por física; llevan el metadato `is_ocean` (`true` en el océano, `false` en el lago).
- Los pinos, rocas y algas son solo visuales: no tienen colisión.

## Entrada

Las teclas están fijadas en el código; el proyecto no define acciones en el `InputMap`.

| Dónde | Qué gestiona |
| --- | --- |
| `main_scene._unhandled_input` | `Q`, `R`, `[`, `]`, `B`, `1`–`4` |
| `PlayerController._unhandled_input` | Ratón, `ESC`, `E`, `T` |
| `PlayerController` con `Input.is_key_pressed` | `W` `A` `S` `D`, `Shift`, `Espacio`, `Ctrl`, `C` |

## Audio

[default_bus_layout.tres](../default_bus_layout.tres) define el bus maestro con un `AudioEffectLowPassFilter` en la posición 0, desactivado por defecto. `UnderwaterController` lo busca exactamente ahí (bus 0, efecto 0) y lo activa al sumergirse. Si se reordena el bus o se quita el efecto, el sonido deja de amortiguarse bajo el agua, sin error.

El sonido ambiente del mar se genera por código con un `AudioStreamGenerator` (ruido filtrado), sin archivos de audio.
