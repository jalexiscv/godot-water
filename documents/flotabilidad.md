# Flotabilidad y balsa

Cómo flotan los objetos, cómo se pilota la balsa y cómo ajustar un objeto flotante nuevo.

Archivos: [buoyancy_body.gd](../scripts/buoyancy_body.gd), [raft_controller.gd](../scripts/raft_controller.gd), [splash_fx.gd](../scripts/splash_fx.gd).

## BuoyancyBody

`BuoyancyBody` es un `RigidBody3D` que flota. En lugar de calcular el volumen sumergido exacto de su forma, reparte por el cuerpo unos puntos de muestreo llamados **sondas**. En cada paso de física, cada sonda pregunta al `WaterManager` la altura del agua en su posición y, si está sumergida, aplica fuerzas en ese punto.

Al aplicar las fuerzas en puntos separados, el cuerpo se inclina solo con las olas: la sonda que queda más hundida empuja más que las demás y genera el par que lo endereza.

### Fuerzas por sonda

Cada sonda se trata como una esfera de radio `probe_radius`. Su fracción sumergida va de 0 (el agua toca la parte inferior de la esfera) a 1 (la esfera está cubierta):

```
frac = clamp( (altura_agua − y_sonda) / (2 · probe_radius) + 0,5,  0,  1 )
```

Con *N* sondas y masa *m*, cada sonda sumergida aplica tres fuerzas:

| Fuerza | Fórmula | Qué consigue |
| --- | --- | --- |
| Empuje | `(1000 · g · m / body_density) / N · sqrt(frac)`, hacia arriba | Flotación. `m / body_density` es el volumen del cuerpo; multiplicado por la densidad del agua y la gravedad da el empuje de Arquímedes total |
| Arrastre | `−v_punto · water_drag · m / N · (0,4 + 0,6 · frac)` | Frena el movimiento dentro del agua. `v_punto` es la velocidad real de ese punto, incluida la rotación del cuerpo |
| Empuje de pendiente | `normal_horizontal · wave_slope_push · m / N · frac` | Desliza el cuerpo «cuesta abajo» por la cara de la ola |

Además, se aplica al cuerpo entero un par que frena la rotación: `−velocidad_angular · water_angular_drag · m · submerged_ratio`.

### Línea de flotación

Un cuerpo flota si `body_density` es menor que 1000 (la densidad del agua). En reposo, el empuje iguala al peso cuando:

```
media de sqrt(frac) = body_density / 1000
```

Cuanto menor es la densidad, más alto flota. Por la raíz cuadrada, el empuje crece deprisa en cuanto una sonda empieza a hundirse.

### Propiedades

| Propiedad | Por defecto | Descripción |
| --- | --- | --- |
| `body_density` | 480 | Densidad en kg/m³. Menos de 1000 flota; más, se hunde |
| `probe_radius` | 0,45 | Radio de cada sonda en metros. Define lo gradual que es la entrada y salida del agua |
| `water_drag` | 0,45 | Freno lineal dentro del agua |
| `water_angular_drag` | 0,85 | Freno de la rotación dentro del agua |
| `wave_slope_push` | 1,6 | Cuánto arrastran las olas al cuerpo en horizontal |
| `probe_offsets` | vacío | Posiciones locales de las sondas |

Estado de solo lectura, actualizado en cada paso de física:

| Variable | Contenido |
| --- | --- |
| `in_water` | `true` si alguna sonda está sumergida |
| `submerged_ratio` | Media de la fracción sumergida de todas las sondas, de 0 a 1 |
| `last_water_level` | Altura media del agua bajo las sondas sumergidas |

Señal `entered_water(impact_pos, impact_speed)`: se emite al pasar de seco a mojado con una velocidad mayor de 2,2 m/s. La escena de muestra la usa para crear una salpicadura.

### Definir las sondas

Las sondas se resuelven en `_ready()`, por este orden de prioridad:

1. **Nodos hijo**: si el cuerpo tiene hijos `Marker3D` cuyo nombre empieza por `Probe`, se usan esos. Es la forma cómoda de colocarlas a mano en una escena del editor.
2. **`probe_offsets`**: si no hay marcadores, se crea uno por cada posición del array.
3. **Por defecto**: si el array está vacío, se crean 8 sondas en las esquinas de una caja de 0,9 × 0,7 × 0,9 m.

Como se resuelven en `_ready()`, hay que asignar `probe_offsets` **antes** de añadir el nodo al árbol. Cambiarlo después no tiene efecto.

Después de añadirlo, hay que llamar a `setup(water_manager)`. Sin esa llamada el cuerpo no recibe fuerzas del agua.

### Objetos de la muestra

| Objeto | Masa | Densidad | Sondas | Radio de sonda | Notas |
| --- | --- | --- | --- | --- | --- |
| Caja | 45 × lado kg | 580 | 8, en las esquinas | 0,35 × lado | `water_drag` 0,55 |
| Tronco | 55 kg | 520 | 3, a lo largo del eje | 0,28 | Valores de arrastre por defecto |
| Boya | 70 kg | 340 | 4, en la base | 0,55 | Centro de masa 0,55 m por debajo del origen para que no vuelque; `water_angular_drag` 1,6 |
| Balsa | 180 kg | 520 | 6, en esquinas y centro de cada lado | 0,44 | Centro de masa 0,35 m por debajo del origen |

Se crean en `_create_floating_crate`, `_create_floating_log` y `_create_buoy` de [main_scene.gd](../scripts/main_scene.gd), que sirven de plantilla.

### Ajuste

| Síntoma | Qué cambiar |
| --- | --- |
| Flota demasiado hundido o se hunde | Baja `body_density` |
| Flota casi fuera del agua | Sube `body_density` |
| Rebota arriba y abajo sin estabilizarse | Sube `water_drag` |
| Gira sin parar o vuelca | Sube `water_angular_drag`, separa más las sondas o baja el centro de masa (`center_of_mass_mode = CUSTOM`) |
| Entra y sale del agua a saltos | Sube `probe_radius` |
| Las olas lo arrastran demasiado | Baja `wave_slope_push` |
| No se inclina con las olas | Usa más sondas y sepáralas hacia los extremos del objeto |

Las sondas deben quedar en los extremos del volumen del objeto. Un cuerpo con una única sonda flota, pero no se inclina.

## Balsa

`RaftController` hereda de `BuoyancyBody` y añade propulsión. Construye su propia geometría: siete troncos, cubierta, mástil con banderín, remo y estela.

Orientación: la **proa es −Z** (donde está el mástil con el banderín rojo) y la popa es +Z (remo y asiento del timonel).

### Pilotaje

El jugador aborda con `E` si está a menos de 4,5 m del centro de la balsa (`can_board`). Mientras pilota:

- `PlayerController` pone `is_piloted = true`, se coloca cada paso de física en `driver_seat` y envía la entrada con `set_pilot_input(forward, turn)`, ambos valores entre −1 y 1.
- La balsa aplica `paddle_force` a lo largo de su proa y `turn_torque` alrededor del eje vertical.
- La velocidad horizontal se limita a `max_speed`.

La propulsión solo actúa si la balsa está en el agua. Varada en la playa no avanza.

| Propiedad | Por defecto | Descripción |
| --- | --- | --- |
| `paddle_force` | 1350 | Fuerza de remo en newtons |
| `turn_torque` | 950 | Par de giro |
| `max_speed` | 8,5 | Velocidad horizontal máxima en m/s mientras se pilota |

El remo se anima al remar o girar, y la estela (`FoamWake`) emite cuando la balsa está en el agua y supera 1,2 m/s.

## Salpicaduras

`SplashFX.spawn_splash(parent, world_pos, intensity)` crea un chorro de partículas de un solo uso en `world_pos` y lo elimina cuando termina.

- `parent` debe estar dentro del árbol de escena.
- `intensity` escala el número de gotas (de 10 a 48), su velocidad y su tamaño. Valores útiles: de 0,6 a 2,2.

```gdscript
body.entered_water.connect(func(pos: Vector3, speed: float) -> void:
    SplashFX.spawn_splash(self, pos, clampf(speed / 5.0, 0.6, 2.2))
)
```
