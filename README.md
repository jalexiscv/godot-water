# Godot Water & Ocean System

Muestra funcional en **Godot 4.7 (Forward+)** de un sistema completo de agua: océano con olas Gerstner, lago elevado, flotabilidad multipunto, balsa navegable, natación y buceo con oxígeno, óptica y audio submarinos, y lluvia con charcos.

Las técnicas están implementadas desde cero en GDScript y shaders de Godot. Todo el contenido es **procedural**: no hay modelos, texturas ni audios externos, y la escena entera se construye por código al arrancar.

## Requisitos

| Requisito | Valor |
| --- | --- |
| Motor | Godot **4.7** (edición estándar, no hace falta .NET) |
| Renderizador | Forward+ (necesario para SSR y para las texturas de profundidad y pantalla que usan los shaders de agua) |
| Dependencias | Ninguna: sin addons ni assets externos |

## Inicio rápido

1. Abre Godot 4.7, pulsa **Importar** y selecciona [project.godot](project.godot).
2. Pulsa **F5**. La escena principal es [scenes/main.tscn](scenes/main.tscn).
3. Haz clic en la ventana para capturar el ratón.

Desde la línea de comandos, con `godot` en el `PATH`:

```sh
godot --path .
```

Apareces en la playa mirando al muelle y a la balsa. Recorrido sugerido para ver todos los sistemas:

1. Camina hacia el mar: el estado pasa de *Caminando* a *Nadando* y, al sumergirte, a *Buceando*.
2. Pulsa `2` para ir al muelle, acércate a la balsa y pulsa `E` para pilotarla.
3. Pulsa `]` varias veces para subir el viento y ver cómo responden la balsa, las boyas y las cajas.
4. Pulsa `R` dos veces para llegar a *Tormenta* y vuelve a la playa (`1`) para ver los charcos.
5. Pulsa `4` para aparecer en el arrecife submarino: tinte por profundidad, cáusticas, burbujas y audio filtrado.
6. Pulsa `3` para ir al lago de montaña: al entrar, el agua, el tinte y la flotabilidad cambian solos de océano a lago.

## Controles

| Tecla | Acción |
| --- | --- |
| `W` `A` `S` `D` + ratón | Mover y mirar |
| Clic izquierdo / `ESC` | Capturar / liberar el cursor |
| `Shift` | Correr, nadar rápido o bucear rápido |
| `Espacio` | Saltar en tierra, ascender en el agua |
| `Ctrl` o `C` | Bucear hacia abajo |
| `E` | Subir o bajar de la balsa (a menos de 4,5 m). A bordo: `W`/`S` reman, `A`/`D` giran |
| `T` | Activar o desactivar el respirador |
| `Q` | Cambiar la calidad del océano: Alta → Baja → Plano |
| `[` / `]` | Bajar / subir el viento (tamaño de las olas) |
| `R` | Cambiar el clima: Despejado → Lluvia ligera → Tormenta |
| `B` | Lanzar una caja flotante delante del jugador (máximo 16 a la vez) |
| `1` `2` `3` `4` | Teletransporte: playa, muelle y balsa, lago de montaña, arrecife submarino |

También se bucea sin pulsar `Ctrl`: basta nadar hacia delante (`W`) mirando hacia abajo.

## Qué incluye

| Sistema | Archivos | Resumen |
| --- | --- | --- |
| Océano | [ocean_system.gd](scripts/ocean_system.gd), [ocean.gdshader](shaders/ocean.gdshader) | 6 ondas Gerstner evaluadas con la misma fórmula en GPU (malla) y CPU (física), malla *clipmap* que sigue a la cámara, 3 calidades en vivo |
| Gestor de agua | [water_manager.gd](scripts/water_manager.gd) | Punto único de consulta: altura, normal y tipo de agua en cualquier posición |
| Lago | [lake_water.gd](scripts/lake_water.gd), [lake.gdshader](shaders/lake.gdshader) | Lago elevado con su propio nivel, oleaje y color |
| Terreno | [island_terrain.gd](scripts/island_terrain.gd), [terrain_wet.gdshader](shaders/terrain_wet.gdshader) | Isla procedural, máscara de costa, humedad, charcos y cáusticas |
| Flotabilidad | [buoyancy_body.gd](scripts/buoyancy_body.gd), [raft_controller.gd](scripts/raft_controller.gd) | Empuje de Arquímedes por sondas, balsa pilotable |
| Jugador | [player_controller.gd](scripts/player_controller.gd) | Caminar, nadar, bucear, oxígeno, respirador y pilotaje |
| Óptica y audio submarinos | [underwater_controller.gd](scripts/underwater_controller.gd), [underwater_post.gdshader](shaders/underwater_post.gdshader) | Línea de flotación exacta en pantalla, tinte, desenfoque, burbujas, filtro pasa-bajos |
| Clima | [weather_controller.gd](scripts/weather_controller.gd) | Lluvia, humedad del terreno y charcos que se forman y se secan |
| Efectos e interfaz | [splash_fx.gd](scripts/splash_fx.gd), [hud_controller.gd](scripts/hud_controller.gd) | Salpicaduras y panel de telemetría |

## Estructura del proyecto

```
godot-water/
├── project.godot            Configuración: escena principal, capas de física, parámetros globales de shader
├── default_bus_layout.tres  Bus de audio maestro con el filtro pasa-bajos submarino
├── scenes/
│   └── main.tscn            Un único nodo raíz; todo lo demás se crea por código
├── scripts/                 Lógica de cada sistema (GDScript)
├── shaders/                 Océano, lago, terreno y postproceso submarino
└── documents/               Documentación técnica
```

## Documentación técnica

| Documento | Contenido |
| --- | --- |
| [Arquitectura](documents/arquitectura.md) | Árbol de nodos, orden de arranque, dependencias entre sistemas, capas de física y parámetros globales |
| [Agua: océano, lago y gestor](documents/agua.md) | Ondas Gerstner, sincronización CPU/GPU, malla clipmap, calidades, API de consulta |
| [Flotabilidad y balsa](documents/flotabilidad.md) | Modelo de fuerzas, sondas, ajuste de objetos flotantes |
| [Jugador y mundo submarino](documents/jugador-y-submarino.md) | Estados de movimiento, oxígeno, cobertura de pantalla, postproceso y audio |
| [Terreno y clima](documents/terreno-y-clima.md) | Generación de la isla, máscara de costa, lluvia y charcos |
| [Referencia de shaders](documents/shaders.md) | Uniforms de cada shader y quién los escribe |
| [Guía de extensión](documents/guia-de-extension.md) | Recetas para añadir lagos y objetos, cambiar las olas, y limitaciones conocidas |

Las propiedades exportadas y los métodos públicos de cada script llevan comentarios `##`, así que también aparecen en la ayuda integrada del editor de Godot (**F1** y busca el nombre de la clase, por ejemplo `OceanSystem`).

## 🤝 Contribución

Este proyecto es Open Source y vive gracias a la comunidad.
1. Haz Fork del repositorio.
2. Crea tu rama (`git checkout -b feature/AmazingFeature`).
3. Asegúrate de ejecutar los tests (`composer test`).
4. Haz Commit (`git commit -m 'Add: New global helper'`).
5. Abre un Pull Request.

---

## 📜 Licencia

Distribuido bajo la Licencia **MIT**. Ver [LICENSE](LICENSE) para más información.

---
*Desarrollado con ❤️ para la comunidad PHP por José Alexis Correa Valencia.*

---

## 🤝 Soporte y Contribuciones

¡Damos la bienvenida a las contribuciones para mejorar Higgs Html!

Si encuentras algún problema, por favor abre un issue en GitHub.

---

## 👨‍💻 Autor

**Jose Alexis Correa Valencia**
*Full Stack Developer & Software Architect*

*   **GitHub**: [@jalexiscv](https://github.com/jalexiscv)
*   **Email**: jalexiscv@gmail.com
*   **Ubicación**: Colombia

---

## ❤️ Donaciones

Si esta librería te ha ayudado a ti o a tu negocio, por favor considera hacer una pequeña donación para apoyar su desarrollo continuo y mantenimiento.

| Método | Detalles |
| :--- | :--- |
| **PayPal** | [jalexiscv@gmail.com](https://www.paypal.com/paypalme/anssible) |
| **Nequi (Colombia)** | `3117977281` |

*¡Gracias por tu apoyo!*
