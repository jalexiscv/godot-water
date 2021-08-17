# Terreno y clima

Cómo se genera la isla, qué es la máscara de costa y cómo la lluvia moja el suelo y forma charcos.

Archivos: [island_terrain.gd](../scripts/island_terrain.gd), [weather_controller.gd](../scripts/weather_controller.gd), [terrain_wet.gdshader](../shaders/terrain_wet.gdshader).

## Terreno

`IslandTerrain` es un `StaticBody3D` que genera, al arrancar, la malla de la isla, su colisión, la máscara de costa y la decoración.

### Función de altura

Todo el terreno sale de una sola función analítica, `sample_height(x, z)`, que devuelve la altura del suelo en cualquier punto. No hay mapa de alturas guardado. La malla, la colisión, la máscara de costa, la colocación de árboles y los puntos de teletransporte llaman a esa misma función, así que siempre coinciden.

La altura es la suma de cinco términos:

| Término | Forma | Aporta |
| --- | --- | --- |
| Masa de la isla | Campana centrada en (0, −18) sobre un fondo a −15,5 m | La isla, con una playa suave hacia +Z y fondo marino alrededor |
| Meseta | Campana de 14,2 m centrada en el lago | La montaña que rodea el lago |
| Cuenca | Hoyo de 13,8 m y radio `lake_radius`, restado | El vaso del lago |
| Colinas | Tres senoides, de unos ±3 m | Relieve orgánico. Se atenúa junto al borde del lago, para que no se abran fugas, y en la playa, para dejar suelo plano donde se formen charcos |
| Arrecife | Campana de 2,4 m centrada en (−12, 48) | Un bajo submarino para bucear |

`sample_normal(x, z)` da la normal por diferencias finitas sobre la misma función.

### Malla y colisión

- Cuadrado de `terrain_size` (240 m) centrado en el origen, con `grid_resolution` (140) celdas por lado, de unos 1,7 m.
- La colisión es un *trimesh* creado a partir de la misma malla, en la capa de física World.

### Lugares de la muestra

El eje +Z apunta de la isla hacia el mar abierto del sur.

| Lugar | Posición (x, z) | Tecla |
| --- | --- | --- |
| Playa (inicio) | (0, 18,5) | `1` |
| Muelle | x = −7,5, de z = 22 a z = 33, cubierta a 1,15 m de altura | `2` |
| Balsa | (−2,5, 34,5) | |
| Arrecife | alrededor de (−12, 48) | `4` |
| Boyas | (0, 52) y (16, 58) | |
| Lago de montaña | centro en (0, −52), nivel 7,8 m | `3` |

### Máscara de costa

`shore_mask_texture` es una textura de 256×256 que cubre todo el terreno y resume, para el shader del océano, cómo es la costa en cada punto. Se genera una vez, al arrancar, muestreando `sample_height`.

| Canal | Contenido | Uso |
| --- | --- | --- |
| R | Altura normalizada: `(h + 25) / 60` | Disponible; el shader del océano no lo usa |
| G | Calma de olas: 0 en la orilla, 1 donde el fondo está a 4,5 m o más de profundidad | Reduce el tamaño de las olas cerca de la costa |
| B | Banda de espuma: 1 a nivel del mar, 0 a ±1,4 m de altura | Espuma costera |

`OceanSystem.setup()` pasa al shader la textura junto con el origen y el tamaño del terreno, para convertir posiciones del mundo en coordenadas de la máscara. Fuera del terreno, el shader asume mar abierto.

La física no lee la textura: `get_shore_calm(x, z)` calcula el mismo valor del canal G directamente de la función de altura.

### Decoración

`_populate_scenery()` coloca los elementos con un generador aleatorio de semilla fija (4242), por lo que la isla es idéntica en cada ejecución:

- **Pinos**: en tierra por encima de 3,2 m y con poca pendiente. Se deja libre un pasillo entre la playa y el lago, y el propio lago.
- **Rocas**: repartidas entre −11 m y 12 m de altura, tanto en tierra como bajo el agua.
- **Algas**: en el fondo de la zona del arrecife.
- **Muelle**: el único elemento decorativo con colisión.

### Propiedades

| Propiedad | Por defecto | Descripción |
| --- | --- | --- |
| `terrain_size` | 240 | Lado del terreno en metros |
| `grid_resolution` | 140 | Celdas por lado de la malla |
| `sea_level` | 0 | Nivel del mar usado para la máscara de costa |
| `lake_center` | (0, −52) | Centro de la cuenca del lago (x, z) |
| `lake_level` | 7,8 | Altura del agua del lago |
| `lake_radius` | 19,5 | Radio de la cuenca |

Estas propiedades se leen en `_ready()`. Para cambiarlas hay que asignarlas antes de añadir el nodo al árbol.

### Material del terreno

[terrain_wet.gdshader](../shaders/terrain_wet.gdshader) pinta el suelo sin texturas:

- **Biomas** por altura y pendiente: fondo marino, arena, hierba y roca en las laderas inclinadas. Alrededor del lago añade una orilla de barro.
- **Franja húmeda de playa**: el suelo hasta 1,6 m sobre el nivel del mar se oscurece y brilla, como arena mojada por el oleaje.
- **Humedad y charcos**: ver la sección de clima.
- **Cáusticas**: patrón de luz animado sobre el suelo sumergido, tanto bajo el océano como bajo el lago. Se desvanece con la profundidad y se atenúa cuando llueve.

## Clima

`WeatherController` gestiona la lluvia y sus efectos. No toca el terreno directamente: publica dos parámetros globales de shader y cada shader reacciona por su cuenta.

### Estados

`R` avanza por los tres estados con `cycle_weather()`:

| Estado | Intensidad objetivo | Velocidad de mojado |
| --- | --- | --- |
| `CLEAR` (Despejado) | 0 | El suelo se seca |
| `LIGHT_RAIN` (Lluvia ligera) | 0,52 | × 0,65 |
| `HEAVY_RAIN` (Tormenta) | 1,0 | × 1,15 |

La intensidad real (`rain_intensity`) no salta: se acerca al objetivo a 0,35 por segundo, así que pasar de despejado a tormenta lleva unos 3 s.

### Humedad y charcos

El controlador lleva dos niveles, ambos entre 0 y 1, que suben mientras llueve y bajan al parar:

| Nivel | Qué representa | Sube (por segundo) | Baja (por segundo) |
| --- | --- | --- | --- |
| `water_level_cracks` | Humedad general del suelo | `cracks_delta_rain` (0,16) × velocidad de mojado | `cracks_delta_dry` (0,07) |
| `water_level_puddles` | Nivel de los charcos; nunca baja de `puddles_min_level` (0,15) | `puddles_delta_rain` (0,11) × velocidad de mojado | `puddles_delta_dry` (0,045) |

Tiempos aproximados con los valores por defecto:

| | Lluvia ligera | Tormenta | Secado |
| --- | --- | --- | --- |
| Suelo empapado | 10 s | 5 s | 14 s |
| Charcos al máximo | 12 s | 7 s | 19 s |

Secar es más lento que mojar: los charcos persisten un rato después de que pare la lluvia.

Estos valores se publican cada frame como globales de shader:

- `rain_amount` = `rain_intensity`
- `water_flood_level` = (`water_level_cracks`, `water_level_puddles`)

### Cómo reacciona el terreno

- **Humedad general** (`water_flood_level.x`): oscurece todo el suelo de forma uniforme.
- **Charcos** (`water_flood_level.y`): un patrón de ruido decide dónde hay charco. Al subir el nivel, baja el umbral del ruido y los charcos crecen y se unen. Solo aparecen en suelo casi plano y por encima de la línea de costa.
- Donde hay charco, el suelo se oscurece, se vuelve casi un espejo (rugosidad 0,05) y su normal se aplana para reflejar el cielo.
- Si además está lloviendo, los charcos muestran anillos de gotas.

Con el nivel mínimo (0,15) apenas hay charcos; al máximo cubren buena parte del suelo plano de la playa.

### Otros efectos de la lluvia

| Efecto | Detalle |
| --- | --- |
| Partículas | Hasta 900 gotas en una caja de 40 × 40 m situada 14 m sobre el jugador, al que sigue. La cantidad escala con la intensidad |
| Bajo el agua | Las gotas dejan de emitirse cuando más de la mitad de la pantalla está sumergida |
| Sol | Su energía baja hasta el 42 % con tormenta |
| Niebla | Más densa (de 0,0018 a 0,0085) y más gris |
| Océano y lago | Anillos de gotas en la superficie, reflejo del cielo más gris y algo más de rugosidad |

### Propiedades

| Propiedad | Por defecto | Descripción |
| --- | --- | --- |
| `cracks_delta_rain` | 0,16 | Velocidad a la que se empapa el suelo |
| `cracks_delta_dry` | 0,07 | Velocidad a la que se seca |
| `puddles_min_level` | 0,15 | Nivel de charcos con tiempo seco |
| `puddles_delta_rain` | 0,11 | Velocidad a la que crecen los charcos |
| `puddles_delta_dry` | 0,045 | Velocidad a la que se secan |

Estado consultable: `weather_state`, `rain_intensity`, `water_level_cracks`, `water_level_puddles` y `get_weather_name()`.
