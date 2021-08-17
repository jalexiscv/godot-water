# Agua: océano, lago y gestor

Cómo se calculan las olas, cómo se mantiene la física sincronizada con lo que se dibuja y cómo consultar el agua desde cualquier script.

Archivos: [water_manager.gd](../scripts/water_manager.gd), [ocean_system.gd](../scripts/ocean_system.gd), [lake_water.gd](../scripts/lake_water.gd), [ocean.gdshader](../shaders/ocean.gdshader), [lake.gdshader](../shaders/lake.gdshader).

## WaterManager: el punto único de consulta

`WaterManager` conoce el océano y todos los lagos. Cualquier sistema que necesite saber algo del agua le pregunta a él.

```gdscript
var info := water_manager.get_water_info(global_position)
if global_position.y < info["height"]:
    print("Bajo el agua de: ", info["name"])
```

`get_water_info(world_pos)` devuelve un diccionario:

| Clave | Tipo | Contenido |
| --- | --- | --- |
| `height` | `float` | Altura (Y mundial) de la superficie del agua en la vertical de ese punto |
| `normal` | `Vector3` | Normal de la superficie en ese punto |
| `is_ocean` | `bool` | `true` si responde el océano, `false` si es un lago |
| `name` | `String` | `"Océano"`, el `lake_name` del lago, o `"Ninguno"` |
| `tint`, `deep_tint` | `Color` | Colores del postproceso submarino para ese cuerpo de agua (somero y profundo) |
| `body` | `Node` | El `OceanSystem` o `LakeWater` que respondió, o `null` |

Reglas de decisión:

1. Si el punto cae dentro de los límites de algún lago registrado, responde ese lago. Los lagos se prueban en orden de registro.
2. Si no, responde el océano.
3. Si no hay océano registrado, devuelve `height = -1000` y `name = "Ninguno"`, de modo que nada se considere sumergido.

`get_water_height(pos)` y `get_water_normal(pos)` son atajos que llaman a `get_water_info` y extraen un campo.

### Coste

`get_water_info` siempre calcula altura **y** normal. En el océano, la normal se obtiene por diferencias finitas con cuatro consultas de altura adicionales, y cada consulta de altura evalúa las ondas tres veces. En calidad Alta, una llamada supone 15 sumas de 6 ondas. Los atajos `get_water_height` y `get_water_normal` pagan el mismo coste completo.

Un `BuoyancyBody` hace una llamada por sonda y por paso de física. Con la escena de muestra es irrelevante, pero conviene tenerlo presente antes de poblar el mar con cientos de objetos.

### Reloj común

`WaterManager` acumula `water_time` en `_process` y lo publica como global de shader. El océano y el lago leen ese mismo valor para sus consultas en CPU. Por eso la ola que levanta una caja es la misma que se ve en pantalla.

## Océano

### Ondas Gerstner

La superficie es la suma de 6 ondas Gerstner. A diferencia de una onda senoidal, una onda Gerstner desplaza cada punto también en horizontal, hacia la cresta, lo que produce crestas afiladas y valles anchos.

Cada onda se define con un `Vector4`: dirección (`x`, `y`), pendiente (`z`, *steepness*) y longitud de onda en metros (`w`). Están en `_base_waves` de `ocean_system.gd` y, con los mismos valores por defecto, en los uniforms `wave_0`…`wave_5` del shader.

| Onda | Dirección | Pendiente | Longitud | Amplitud | Velocidad | Periodo |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | (0,97, 0,24) | 0,22 | 34,0 m | 1,19 m | 7,28 m/s | 4,67 s |
| 1 | (0,85, −0,52) | 0,18 | 22,0 m | 0,63 m | 5,86 m/s | 3,76 s |
| 2 | (0,45, 0,89) | 0,15 | 13,5 m | 0,32 m | 4,59 m/s | 2,94 s |
| 3 | (−0,35, 0,93) | 0,12 | 8,5 m | 0,16 m | 3,64 m/s | 2,33 s |
| 4 | (0,92, 0,39) | 0,09 | 5,2 m | 0,07 m | 2,85 m/s | 1,83 s |
| 5 | (−0,72, −0,69) | 0,07 | 3,4 m | 0,04 m | 2,30 m/s | 1,48 s |

Amplitud, velocidad y periodo no se configuran: se derivan de la pendiente y la longitud. Los valores de la tabla corresponden a viento 1,0 y mar abierto.

Para una onda con dirección unitaria **d**, pendiente *s* y longitud *λ*:

```
k = 2π / λ                 número de onda
c = sqrt(g / k)            velocidad de fase (aguas profundas, g = 9,8)
a = s / k                  amplitud
f = k · (d · xz − c · t)   fase

desplazamiento = ( d.x · a · cos f,   a · sin f,   d.y · a · cos f )
```

Todas las direcciones se rotan `wind_direction_deg` grados al arrancar.

### Escala efectiva

La pendiente de cada onda se multiplica por una escala que depende de tres cosas:

```
escala = viento × factor de calidad × calma de costa
```

- **Viento** (`wind_speed`): de 0,15 a 1,85, se cambia con `[` y `]` o con `set_wind_speed()`.
- **Factor de calidad**: 1,0 en Alta, 0,85 en Baja.
- **Calma de costa**: de 0,12 en la orilla a 1,0 donde el fondo está a 4,5 m o más bajo el nivel del mar. Evita que olas de un metro atraviesen la playa.

Con el viento por defecto, la suma de pendientes de las 6 ondas es 0,83. Por encima de 1,0 las crestas Gerstner empiezan a plegarse sobre sí mismas; eso ocurre a partir de viento ≈ 1,2 en Alta. El efecto es un mar más picado y, con viento máximo, crestas que pueden solaparse.

### Consulta de altura en CPU

`OceanSystem.get_water_height(world_pos)` responde: «¿a qué altura está el agua justo en esta vertical?».

Como las ondas Gerstner mueven los puntos en horizontal, evaluar la onda en `(x, z)` da la altura de un punto que ya no está en `(x, z)`. La función lo corrige iterando:

1. Evalúa el desplazamiento en la posición estimada (empieza siendo la consultada).
2. Resta el desplazamiento horizontal a la posición consultada para obtener una estimación mejor del punto de la malla que acaba en esa vertical.
3. Repite una vez más y evalúa la altura en la estimación final.

Dos iteraciones bastan para que los objetos flotantes sigan la superficie dibujada.

`get_water_normal(world_pos)` obtiene la normal por diferencias finitas, con cuatro consultas de altura a 0,35 m alrededor del punto.

### Qué coincide entre CPU y GPU, y qué no

La fórmula, las seis ondas, el reloj y la calma de costa son los mismos. Hay tres diferencias deliberadas o pendientes:

| Diferencia | Efecto |
| --- | --- |
| El shader atenúa las olas entre 140 y 420 m de la cámara para evitar parpadeo en el horizonte. La CPU no. | Un objeto flotante a más de 140 m de la cámara sube y baja más de lo que muestra la malla. |
| El shader lee la calma de costa de una textura de 256×256; la CPU la calcula con la función exacta del terreno. | Diferencias de centímetros muy cerca de la orilla. |
| `wave_speed` y la dirección del viento solo se envían al shader al arrancar. | Ver [limitaciones conocidas](guia-de-extension.md#limitaciones-conocidas). |

### Malla clipmap

El océano no es un plano enorme con resolución uniforme. Es una rejilla cuadrada con celdas pequeñas alrededor de la cámara y celdas que crecen geométricamente hacia el borde. Al ser una única rejilla (las mismas coordenadas en ambos ejes), no hay grietas ni uniones en T entre niveles de detalle.

Cada frame, la malla se coloca bajo la cámara, redondeando su posición a múltiplos del tamaño de la celda interior. Así, en la zona uniforme los vértices caen siempre en las mismas posiciones del mundo y las olas no «nadan» al moverse la cámara.

Se construyen tres mallas al arrancar, una por calidad:

| Calidad | Ondas | Celda interior | Zona uniforme | Alcance total | Vértices | Triángulos |
| --- | --- | --- | --- | --- | --- | --- |
| Alta (`WAVE_DISPLACEMENT_HIGH`) | 6 | 0,75 m | ±39 m | ±198 m | 23 409 | 46 208 |
| Baja (`WAVE_DISPLACEMENT_LOW`) | 3 | 1,5 m | ±42 m | ±273 m | 8 649 | 16 928 |
| Plano (`FLAT`) | 0 | 8,0 m | ±96 m | ±367 m | 1 681 | 3 200 |

El alcance es la distancia desde la cámara hasta el borde de la malla. En las tres calidades siguen activos la refracción, la absorción por profundidad y la espuma de orilla; lo que cambia es la geometría y el número de ondas.

`set_quality()` cambia la malla, el paso de redondeo y los uniforms `active_waves` y `wave_scale`. La consulta en CPU usa el mismo número de ondas, así que en Plano los objetos flotan sobre agua quieta.

### Apariencia

El shader del océano combina:

- **Absorción por profundidad** (Beer-Lambert): compara la profundidad de la escena con la de la superficie para saber cuánta agua atraviesa la luz. El rojo se absorbe antes que el verde y el azul, así que el fondo se ve turquesa en lo somero y azul oscuro en lo profundo.
- **Refracción**: desplaza la imagen del fondo según la normal. Descarta muestras de objetos que están delante del agua para que no «sangren» sobre la superficie.
- **Fresnel**: más reflejo cuanto más rasante es la mirada.
- **Espuma**: en la orilla (poca profundidad y banda costera de la máscara) y en las crestas más comprimidas (*whitecaps*).
- **Detalle fino**: seis ondulaciones senoidales pequeñas que solo afectan a la normal, más anillos de gotas cuando llueve.
- **Vista desde abajo**: la cara inferior se dibuja con una ventana de Snell (se ve el exterior solo mirando casi en vertical).

Los uniforms ajustables están en la [referencia de shaders](shaders.md#oceangdshader).

### Propiedades y métodos

| Miembro | Descripción |
| --- | --- |
| `sea_level` | Altura del nivel del mar en reposo |
| `wind_speed` | Multiplicador del tamaño de las olas. Cámbialo con `set_wind_speed()` para que llegue al shader |
| `wave_speed` | Multiplicador del tiempo de las olas |
| `wind_direction_deg` | Rotación aplicada a todas las ondas al arrancar |
| `quality` | Calidad inicial |
| `setup(manager, island, cam)` | Registra el océano y le da terreno y cámara |
| `set_quality(q)` / `cycle_quality()` | Cambia la calidad en vivo |
| `set_wind_speed(v)` | Cambia el viento, limitado a 0,15–1,85 |
| `get_water_height(pos)` / `get_water_normal(pos)` | Consulta en CPU |
| `get_effective_scale(x, z)` | Escala de ola en un punto, ya con calidad y calma de costa |

## Lago

`LakeWater` es un cuerpo de agua con nivel propio, pensado para agua tranquila a cualquier altura. Su nivel es la coordenada Y del nodo.

- **Oleaje**: una ondulación suave, `sin(x·0,7 + t·1,4) · cos(z·0,65 − t·1,1) · wave_amp`. La misma expresión está en el shader del lago y en `get_water_height()`.
- **Límites** (`is_in_bounds`): un cilindro de radio `radius` centrado en el nodo, desde 10 m por debajo del nivel hasta 4 m por encima. Dentro de él, el `WaterManager` da prioridad al lago sobre el océano.
- **Malla visible**: un plano cuadrado de lado 2,1 × `radius`. El volumen jugable es circular; la forma visible de la orilla la da el terreno al cortar el plano.
- **Color bajo el agua**: `underwater_tint` y `underwater_deep_tint` se entregan al postproceso submarino a través de `get_water_info`, por lo que cada lago puede tener su propio tono.

En la muestra, el lago está a 7,8 m de altura en una cuenca de la montaña. El terreno define la cuenca con un radio de 19,5 m y el lago usa un radio de 17,5 m.

| Propiedad | Por defecto | Descripción |
| --- | --- | --- |
| `lake_name` | `"Lago de Montaña"` | Nombre mostrado en el HUD |
| `radius` | 17,5 | Radio del volumen jugable |
| `wave_amp` | 0,04 | Amplitud del oleaje en metros |
| `underwater_tint` | verde azulado | Tinte submarino somero |
| `underwater_deep_tint` | verde oscuro | Tinte submarino profundo |

Para añadir otro lago, consulta la [guía de extensión](guia-de-extension.md#añadir-un-lago).
