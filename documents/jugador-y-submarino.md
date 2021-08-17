# Jugador y mundo submarino

Estados de movimiento del jugador, sistema de oxígeno, y cómo se calculan la imagen y el sonido bajo el agua.

Archivos: [player_controller.gd](../scripts/player_controller.gd), [underwater_controller.gd](../scripts/underwater_controller.gd), [underwater_post.gdshader](../shaders/underwater_post.gdshader), [hud_controller.gd](../scripts/hud_controller.gd).

## Jugador

`PlayerController` es un `CharacterBody3D` en primera persona: una cápsula de 1,75 m con la cámara a 1,58 m del suelo. Construye su propio cuerpo, cabeza, cámara y luz de buceo en `_ready()`.

### Estados de movimiento

El jugador está siempre en uno de cuatro estados (`MoveState`). Salvo `RAFTING`, el estado se recalcula en cada paso de física comparando la posición del cuerpo con la altura del agua que devuelve el `WaterManager`.

| Estado | Cuándo | Movimiento |
| --- | --- | --- |
| `WALKING` | La cintura (0,92 m sobre los pies) está por encima del agua | Suelo, gravedad y salto. 5,2 m/s, 8,4 m/s corriendo. Con los pies en el agua, un 22 % más lento |
| `SWIMMING` | La cintura está bajo el agua y no se cumple ninguna condición de buceo | Horizontal sobre la superficie. 3,8 m/s, 6,2 m/s con `Shift`. El cuerpo sube y baja con las olas |
| `DIVING` | En el agua y además: se pulsa `Ctrl` o `C`, **o** se avanza con `W` mirando más de unos 26° hacia abajo, **o** la cámara está más de 0,55 m bajo la superficie | Libre en 3D en la dirección de la cámara, sin gravedad. 5,4 m/s, un 30 % más con `Shift`. `Espacio` sube, `Ctrl`/`C` baja |
| `RAFTING` | Tras pulsar `E` cerca de la balsa | El jugador va fijo al asiento. `W`/`S` y `A`/`D` se envían a la balsa; el ratón solo gira la cabeza |

Transiciones a tener en cuenta:

- **De nadar a bucear** no hace falta ninguna tecla especial: basta mirar hacia abajo y avanzar.
- **De bucear a nadar**: al ascender, cuando el cuerpo se acerca a la superficie con velocidad hacia arriba.
- **Salir del agua**: nadando, `Espacio` impulsa hacia arriba; si además se está tocando el fondo o una pared (una orilla, el muelle), da un salto que permite subirse.
- **Teletransporte** (`teleport_to`): si el jugador está en la balsa, primero se baja.

Al nadar, el cuerpo se mantiene con los pies 1,18 m por debajo de la superficie, lo que deja la cámara unos 40 cm por encima del agua y siguiendo las olas.

### Oxígeno, respirador y vida

La cabeza se considera sumergida cuando más de la mitad de la pantalla está bajo el agua (`screen_coverage` del controlador submarino mayor que `air_coverage_threshold`, 0,5 por defecto). No depende del estado de movimiento.

| Situación | Efecto |
| --- | --- |
| Cabeza sumergida, sin respirador | El aire de los pulmones baja 1 s por segundo. Dura 25 s |
| Cabeza sumergida, respirador activo (`T`) y con carga | El respirador baja 1 s por segundo (600 s en total) y los pulmones se rellenan a 4 s por segundo |
| Pulmones vacíos | Ahogamiento: −10 de vida cada 0,75 s |
| Vida a 0 | Reaparece en la playa con la vida y los pulmones llenos |
| Cabeza fuera del agua | Los pulmones se rellenan a 8 s por segundo y la vida se recupera a 3 puntos por segundo |

El respirador no se recarga: una vez gastados sus 600 s, deja de hacer efecto hasta reiniciar.

**Luz de buceo**: un foco unido a la cámara que se enciende solo con la cabeza sumergida, si el respirador está activo o la cámara está a más de 2,5 m de profundidad.

### Propiedades exportadas

| Propiedad | Por defecto | Descripción |
| --- | --- | --- |
| `walk_speed` / `sprint_speed` | 5,2 / 8,4 | Velocidad a pie, en m/s |
| `swim_speed` / `swim_sprint_speed` | 3,8 / 6,2 | Velocidad nadando en superficie |
| `dive_speed` | 5,4 | Velocidad buceando |
| `jump_velocity` | 5,4 | Velocidad vertical inicial del salto |
| `mouse_sensitivity` | 0,0022 | Radianes de giro por píxel de movimiento del ratón |
| `max_lung_air` | 25 | Segundos de aire en los pulmones |
| `max_rebreather_air` | 600 | Segundos de carga del respirador |
| `air_coverage_threshold` | 0,5 | Fracción de pantalla sumergida a partir de la cual no se puede respirar |

### Estado consultable

Variables públicas que lee el HUD y que puede leer cualquier otro script:

| Variable | Contenido |
| --- | --- |
| `move_state` | Estado actual (`get_state_name()` da el texto) |
| `is_in_water` | La cintura está bajo el agua |
| `current_water_name` | Nombre del cuerpo de agua si los pies están dentro; `"Tierra"` si no |
| `current_water_level` | Altura del agua en la posición del jugador |
| `current_depth` | Profundidad de la cámara bajo la superficie (0 si está fuera) |
| `health`, `lung_air`, `rebreather_air` | Vida y reservas de aire |
| `use_rebreather`, `is_drowning` | Respirador activo; se está ahogando |
| `can_interact_raft` | Está pilotando o lo bastante cerca de la balsa para abordar |

Señal `splash_triggered(world_pos, intensity)`: se emite al entrar al agua con velocidad vertical mayor de 2,2 m/s.

## Controlador submarino

`UnderwaterController` decide cuánta pantalla está bajo el agua y, a partir de ahí, gobierna el postproceso, las burbujas y el sonido. Es un `CanvasLayer` en la capa 5, por debajo del HUD (capa 10), de modo que el desenfoque no afecta a la interfaz.

### Cobertura de pantalla

El valor central es `screen_coverage`: la fracción de la pantalla, medida desde el borde inferior, que queda por debajo de la superficie del agua. Vale 0 fuera del agua, 1 completamente sumergido y valores intermedios cuando la línea de flotación cruza la pantalla.

Se calcula proyectando las esquinas de la pantalla al plano cercano de la cámara y comparando su altura con la del agua:

```
screen_coverage = (altura_agua − y_esquina_inferior) / (y_esquina_superior − y_esquina_inferior)
```

Con la misma proyección se obtiene la inclinación de la línea (`waterline_tilt`) cuando la cámara está ladeada respecto al horizonte.

Como la altura del agua viene del `WaterManager`, la línea sube y baja con las olas y funciona igual en el océano que en un lago.

### Umbrales

Cada efecto se activa a partir de una cobertura distinta:

| `screen_coverage` | Efecto | Dónde |
| --- | --- | --- |
| > 0,01 | Postproceso visible (`is_underwater`) | `UnderwaterController` |
| > 0,35 | Aparece la barra de oxígeno | `HudController` |
| > 0,45 | Filtro pasa-bajos en el audio | `UnderwaterController` |
| > 0,50 | No se puede respirar; la lluvia deja de dibujarse | `PlayerController`, `WeatherController` |
| > 0,65 | Burbujas delante de la cámara | `UnderwaterController` |

### Postproceso

Un `ColorRect` a pantalla completa con [underwater_post.gdshader](../shaders/underwater_post.gdshader). Solo altera la parte de la imagen que queda por debajo de la línea de flotación:

1. **Distorsión**: ondulación suave de la imagen.
2. **Desenfoque**: cinco muestras, más amplio cuanto mayor es la profundidad.
3. **Tinte**: mezcla entre el tinte somero y el profundo del cuerpo de agua actual, según `depth_factor`.
4. **Menisco**: una línea clara justo en la frontera entre aire y agua.
5. **Viñeta**: oscurece las esquinas, más con la profundidad.

`depth_factor` es la profundidad de la cámara dividida entre `max_depth_for_tint` (16 m por defecto), limitada a 1. A partir de esa profundidad, el tinte y el desenfoque ya no aumentan.

Los colores del tinte vienen de `get_water_info`, así que cambian solos al pasar del océano al lago. Los uniforms están en la [referencia de shaders](shaders.md#underwater_postgdshader).

### Audio

- **Filtro pasa-bajos**: el controlador usa el efecto 0 del bus maestro, definido en [default_bus_layout.tres](../default_bus_layout.tres). Al sumergirse lo activa y baja la frecuencia de corte de 1600 Hz en la superficie a 420 Hz a 16 m o más.
- **Ambiente procedural**: un `AudioStreamGenerator` produce el rumor del mar a partir de ruido blanco filtrado, con un vaivén lento de unos 7 s. Suena más fuerte cuanto más cerca está la cámara del nivel del agua y más apagado bajo el agua. No usa archivos de audio.

En modo *headless* el generador de audio no se crea.

Al salir del árbol, el controlador para el audio y desactiva el filtro, para que no quede activo en otras escenas.

### Estado consultable

| Variable | Contenido |
| --- | --- |
| `screen_coverage` | Fracción de pantalla sumergida, de 0 a 1 |
| `depth_under_water` | Profundidad de la cámara en metros |
| `is_underwater` | `screen_coverage > 0,01` |

## HUD

`HudController` solo lee el estado de los demás sistemas; no cambia nada. Muestra:

- **Panel izquierdo**: zona de agua, estado de movimiento, nivel del agua, profundidad y cobertura de la cámara, calidad del océano, viento, clima, nivel de charcos y respirador.
- **Panel derecho**: resumen de controles.
- **Aviso inferior**: indicación para abordar la balsa o controles de pilotaje.
- **Barras**: oxígeno o respirador cuando la cámara se sumerge o falta aire; vida cuando el jugador se ahoga o está herido.
