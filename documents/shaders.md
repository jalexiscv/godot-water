# Referencia de shaders

Uniforms de cada shader, sus valores por defecto y quién los escribe. Para entender qué hace cada uno, consulta [Agua](agua.md), [Terreno y clima](terreno-y-clima.md) y [Jugador y mundo submarino](jugador-y-submarino.md).

| Shader | Tipo | Se aplica a | Material accesible desde |
| --- | --- | --- | --- |
| [ocean.gdshader](../shaders/ocean.gdshader) | `spatial` | Malla clipmap del océano | `OceanSystem.ocean_material` |
| [lake.gdshader](../shaders/lake.gdshader) | `spatial` | Plano del lago | `LakeWater.lake_material` |
| [terrain_wet.gdshader](../shaders/terrain_wet.gdshader) | `spatial` | Malla del terreno | `IslandTerrain.terrain_material` |
| [underwater_post.gdshader](../shaders/underwater_post.gdshader) | `canvas_item` | `ColorRect` a pantalla completa | Privado en `UnderwaterController` |

Hay dos clases de uniforms:

- **Gestionados**: un script los escribe, al arrancar o cada frame. Cambiarlos a mano no sirve, porque se sobrescriben o desincronizan la física.
- **De apariencia**: ningún script los toca. Se ajustan editando el valor por defecto en el shader o en ejecución con `set_shader_parameter`:

```gdscript
ocean.ocean_material.set_shader_parameter("deep_color", Color(0.02, 0.05, 0.12))
ocean.ocean_material.set_shader_parameter("foam_depth_threshold", 2.0)
```

## Parámetros globales

Los cuatro globales (`water_time`, `water_ocean_level`, `rain_amount`, `water_flood_level`) se declaran en `project.godot` y se describen en [Arquitectura](arquitectura.md#parámetros-globales-de-shader). Un shader que declare `global uniform` con uno de esos nombres recibe el valor sin más configuración.

## ocean.gdshader

Gestionados:

| Uniform | Tipo | Lo escribe | Descripción |
| --- | --- | --- | --- |
| `wave_0` … `wave_5` | `vec4` | `OceanSystem`, al arrancar | Ondas Gerstner ya rotadas por el viento: `xy` dirección, `z` pendiente, `w` longitud de onda |
| `wave_scale` | `float` | `set_quality()`, `set_wind_speed()` | Multiplicador de pendiente (viento × factor de calidad) |
| `wave_speed` | `float` | `OceanSystem`, al arrancar | Multiplicador del tiempo de las olas |
| `active_waves` | `int` | `set_quality()` | Cuántas ondas se suman: 6, 3 o 0 |
| `shore_mask` | `sampler2D` | `OceanSystem.setup()` | Máscara de costa del terreno |
| `terrain_origin` | `vec2` | `OceanSystem.setup()` | Esquina (x, z) del terreno, para convertir posición del mundo en coordenadas de la máscara |
| `terrain_size` | `float` | `OceanSystem.setup()` | Lado del terreno en metros |

De apariencia:

| Uniform | Por defecto | Rango | Descripción |
| --- | --- | --- | --- |
| `absorption_coeff` | (0,42, 0,08, 0,045) | | Absorción por metro de agua en rojo, verde y azul. Valores mayores oscurecen antes ese canal |
| `shallow_color` | turquesa | | Color del agua somera |
| `deep_color` | azul oscuro | | Color del agua profunda y de la cara inferior |
| `sss_color` | verde azulado | | Brillo añadido en las crestas |
| `foam_color` | blanco | | Color de la espuma |
| `refraction_strength` | 0,035 | 0–0,15 | Cuánto deforma la superficie la imagen del fondo |
| `fresnel_power` | 5,0 | 1–8 | Exponente del Fresnel. Más alto concentra el reflejo en ángulos rasantes |
| `foam_depth_threshold` | 1,1 | 0,05–3 | Profundidad en metros por debajo de la cual hay espuma de orilla |
| `crest_foam_threshold` | 0,58 | 0,2–1,5 | Compresión de cresta a partir de la cual hay espuma. Más bajo, más espuma |

## lake.gdshader

| Uniform | Por defecto | Rango | Lo escribe | Descripción |
| --- | --- | --- | --- | --- |
| `wave_amp` | 0,04 | 0–0,2 | `LakeWater`, desde su propiedad `wave_amp` | Amplitud del oleaje. Debe coincidir con la que usa la física |
| `shallow_color` | verde azulado | | | Color del agua somera |
| `deep_color` | verde oscuro | | | Color del agua profunda |
| `absorption_coeff` | (0,55, 0,22, 0,18) | | | Absorción por metro. Más alta que en el océano: agua más turbia |

Para cambiar el oleaje del lago, modifica la propiedad `wave_amp` del nodo antes de añadirlo al árbol, no el uniform, para que física e imagen sigan iguales.

## terrain_wet.gdshader

Todos sus uniforms son gestionados. `IslandTerrain` los escribe al arrancar desde sus propiedades del mismo nombre.

| Uniform | Por defecto | Descripción |
| --- | --- | --- |
| `lake_level` | 7,8 | Altura del agua del lago, para la orilla de barro y las cáusticas |
| `lake_center` | (0, −52) | Centro del lago (x, z) |
| `lake_radius` | 19,5 | Radio de la cuenca |

Los colores de los biomas, los umbrales de altura y la forma de los charcos son constantes dentro del shader.

## underwater_post.gdshader

Gestionados, escritos cada frame por `UnderwaterController` mientras hay algo de pantalla sumergida:

| Uniform | Descripción |
| --- | --- |
| `screen_coverage` | Fracción de pantalla bajo el agua, de 0 a 1 |
| `waterline_tilt` | Inclinación de la línea de flotación en pantalla |
| `depth_factor` | Profundidad normalizada de la cámara, de 0 a 1 |
| `water_tint`, `deep_tint` | Tinte somero y profundo del cuerpo de agua actual |
| `effect_time` | Tiempo para animar la distorsión |

De apariencia:

| Uniform | Por defecto | Rango | Descripción |
| --- | --- | --- | --- |
| `transition_height` | 0,025 | 0,005–0,08 | Grosor de la transición entre aire y agua, en fracción de la altura de pantalla |
| `blur_amount` | 1,4 | 0–3 | Radio del desenfoque en píxeles, antes de escalar por profundidad |
| `distortion_amount` | 0,0045 | 0–0,015 | Amplitud de la ondulación de la imagen |

El material de este shader es privado del controlador. Para cambiar los uniforms de apariencia, edita sus valores por defecto en el shader.

## Notas comunes

- **Profundidad y pantalla**: los shaders del océano y del lago leen la textura de profundidad y la de pantalla para calcular cuánta agua hay hasta el fondo y refractarlo. En Godot, la textura de pantalla solo contiene la geometría opaca, así que los objetos transparentes que estén bajo el agua (por ejemplo, partículas con transparencia) no aparecen en la refracción.
- **Dos caras**: ambos shaders de agua usan `cull_disabled` y distinguen con `FRONT_FACING` entre la vista desde arriba y desde abajo.
- **Renderizador**: el proyecto está configurado para Forward+. La reconstrucción de profundidad incluye una rama para el renderizador Compatibility, pero efectos del entorno como SSR solo existen en Forward+.
