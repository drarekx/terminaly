# Roadmap

Orden aproximado por versiones. Esfuerzo: **S** (horas), **M** (1–2 días), **L** (varios días). Lo marcado con ★ lo ha pedido el usuario.

## v0.3 — Pulido visual ✅

Hecho: menús en popover, botones legibles, escala tipográfica, interfaz en español (con selector de idioma), 6 temas de terminal y elección de fuente, zoom de panel (⌘↩) y arrastrar sesiones a paneles.

| | Mejora | Qué y por qué | Esfuerzo |
|---|---|---|---|
| ★ | Menús con más espacio | Los menús nativos de macOS no permiten cambiar el alto de fila. Los menús que más se usan (nueva sesión, workspace, proyecto, sesión) pasan a popovers propios: filas de 32–36 px, icono, texto a 13 pt y atajo alineado a la derecha. Los menús contextuales secundarios se quedan nativos. | M |
| ★ | Botones más legibles | Mínimo 13 pt y contraste 4,5:1 en todo texto de botón; alto mínimo de 32 px (28 px en la barra lateral); estados hover/pressed visibles. Los botones de solo icono de la barra superior muestran la etiqueta al pasar el ratón, y la acción principal ("New Session") lleva texto. | S |
| | Escala tipográfica | Fijar 4 tamaños (11/12/13/17) y 3 pesos en `Theme`, y que ninguna vista use tamaños sueltos. Hoy hay demasiados 11 pt en gris claro. | S |
| | Interfaz en español | String Catalog con es/en; el idioma sigue al del sistema. | S |
| | Temas de terminal | Esquemas de color (Graphite, Solarized, Dracula…), elegir fuente, interlineado y opacidad. | M |
| | Zoom de panel | ⌘↩ maximiza el panel con foco y vuelve al layout al repetir. | S |
| | Arrastrar sesiones a paneles | Soltar una sesión de la barra lateral en un panel o en su borde (crea un split en ese lado). | M |

## v0.4 — Agentes

| | Funcionalidad | Qué y por qué | Esfuerzo |
|---|---|---|---|
| ✅ | Aprobar desde la notificación | Botones «Permitir» / «Denegar» en la notificación y en la cabecera del panel cuando Claude pide permiso, sin tener que ir al terminal. | M |
| ✅ | Reanudar tras reiniciar el Mac | El hook guarda el `session_id` de Claude; «Reanudar» relanza con `claude --resume <id>` en la misma carpeta. Hoy, tras un reinicio, solo se puede empezar de cero. | M |
| | Más agentes con estado | ✅ Codex (hooks en `~/.codex/hooks.json`: estado, avisos, permisos y reanudar). Pendiente: notificaciones OSC 9/777 de cualquier programa, para estado y avisos sin depender de la heurística de salida. | M |
| ✅ | Worktrees por sesión | «Nueva sesión en worktree»: crea la rama y el worktree, y muestra la rama en la fila. Varios agentes en el mismo repo sin pisarse. | M |
| | Buscar en el historial | ⌘F en el panel (la barra de búsqueda de SwiftTerm) y búsqueda global sobre los logs del daemon desde la paleta. | M |
| | Plantillas de proyecto | Un proyecto puede definir sus sesiones de arranque (p. ej. Claude + `npm run dev` + shell) y lanzarlas con un clic. | S |

## v0.5 — Sesiones en la red local ★

✅ ★ **Acceso desde el navegador** (`tly web`): Ajustes → Web abre las sesiones de este Mac a cualquier navegador de la red local o de la VPN, con token. Lista de sesiones con estado, terminal en directo (xterm.js), Permitir/Denegar, pausa y teclas rápidas en el móvil. Sesiones paradas con «Reanudar conversación» / «Empezar de cero», sesión nueva con un preset desde el «+» de cada proyecto, espacios de trabajo con sus colores, proyectos plegables, menú de sesión con clic derecho (pausar, reiniciar, detener, reanudar) y memoria y CPU en directo. Desde la web también se añaden proyectos («+» de la cabecera) y se eliminan sesiones, con confirmación (la app lo aplica: `web-changes.json`). Y se reinicia el servicio de sesiones (panel de recursos), para cargar el daemon nuevo tras una actualización. Archivar sigue solo en la app.

Pendiente: ver y controlar las sesiones de otro Mac de la misma red como si fueran locales, dentro de la app.

**Cómo funcionaría**
- **Activación manual en cada Mac, desactivada por defecto**: Ajustes → «Compartir este Mac». El daemon `tly` abre entonces un puerto TCP; si está desactivado, no escucha en red.
- **Descubrimiento con Bonjour** (`_terminaly._tcp`): los Macs con Terminaly aparecen solos en «Cerca de ti», sin escribir IPs.
- **Emparejado con código**: el Mac anfitrión muestra un código de 6 dígitos y el otro lo introduce. Se intercambian certificados y quedan anclados: en adelante, conexión TLS mutua sin código.
- **Permisos por dispositivo**: solo ver, o ver y controlar (escribir y aprobar). Se revocan desde Ajustes.
- **En la barra lateral**: cada Mac remoto es una sección con su nombre y un indicador de conexión; sus sesiones muestran estado, notificaciones y salida en directo usando el mismo protocolo de frames que ya existe.
- **Coste**: el daemon sigue siendo un único proceso; solo se añade un listener TCP mientras está activo.

**Por fases**
1. Descubrimiento, emparejado y lista de sesiones remotas en solo lectura. (L)
2. Ver la salida en directo y adjuntarse (`tly attach host:id` también desde la CLI). (M)
3. Control: escribir, aprobar permisos y lanzar sesiones nuevas en el remoto. (M)

**Más adelante**: acceso fuera de la red local (relay o Tailscale) y una app para iPhone que reciba los avisos y apruebe permisos.

## v0.6 — Swarm ★ ✅

Varios agentes trabajando a la vez bajo un agente «jefe». Terminaly no orquesta: da las primitivas y el jefe (una sesión normal) decide. Sin LLM ni procesos nuevos en el daemon.

| | Funcionalidad | Qué y por qué | Esfuerzo |
|---|---|---|---|
| ✅ | Primitivas en `tly` | `tly new --prompt --worktree --title` (la sesión lanzada desde dentro de otra queda como su worker), `tly ask` (envía, espera el turno y devuelve la respuesta), `tly result`, `tly wait` con varias sesiones y `--any`, `kill/rm --tree`. Turnos contados en el daemon: ya no hay carrera entre `send` y `wait`. Límites: un worker no lanza workers y máximo 6 por jefe. | M |
| ✅ | Workers en la barra lateral | Anidados bajo su jefe y plegables, con resumen en la fila del jefe («Pide respuesta 1 · Trabajando 3»). También en la web (sin plegar). | M |
| ✅ | Ver el swarm | «Ver swarm» en el menú del jefe: abre al jefe y sus workers en rejilla de paneles. | S |
| ✅ | Qué hace cada agente | La herramienta en curso («Edit AppStore.swift», «Bash: npm test») en la línea de estado de la barra lateral, la cabecera del panel y la web. | S |
| ✅ | Ver cambios | Archivos cambiados (+/−) de la carpeta de una sesión y commits de su rama que no están en la principal, para revisar workers antes de integrar. | S |
| ✅ | Limpieza | «Quitar workers terminados»: borra los que están listos o han terminado y quita sus worktrees (sin forzar; la rama se conserva). | S |
| ✅ | Skill para el jefe | Skill `terminaly-swarm` instalable desde Ajustes → Agentes: enseña al agente a dividir, lanzar en worktrees, esperar, revisar e integrar con `tly`. | S |
| ✅ | Límite configurable | Máximo de workers por jefe en Ajustes → Agentes (1–16, por defecto 6); se aplica sin reiniciar el daemon. | S |
| ✅ | opencode | Plugin instalable desde Ajustes → Agentes: estado, permisos, notificaciones, respuesta del turno y reanudar. Con él, opencode sirve de jefe o de worker en un swarm (`tly new --command opencode`). | M |

Los permisos de un worker los aprueba la persona (barra y notificación de siempre), no el jefe. Fuera de alcance por ahora: mensajes entre workers, memoria compartida y merge automático de ramas.

## v0.7 — Productividad

| | Funcionalidad | Qué y por qué | Esfuerzo |
|---|---|---|---|
| ✅ | Icono en la barra de menús | Sesiones que piden respuesta y aprobación rápida sin abrir la ventana. | M |
| ✅ | Enviar a varias sesiones | Escribir un prompt una vez y mandarlo a las sesiones seleccionadas, con casillas o `@nombre` (⇧⌘B). | S |
| ✅ | Fijar sesiones | «Fijar arriba»: las fijadas van primero en su proyecto, también en la web. | S |
| ✅ | Limpiar contexto | Manda `/clear` (Claude) o `/new` (Codex, opencode) desde el menú de la sesión; «Reanudar» sigue a la conversación nueva. | S |
| ✅ | Filtros y búsqueda | Filtrar la barra lateral por estado y buscar sesiones por nombre, proyecto o rama (⇧⌘F). | S |
| ✅ | Saltar a la que pide respuesta | ⌘J recorre las sesiones que piden respuesta de todos los workspaces. | S |
| ✅ ★ | Pausar sesiones y ver el consumo | Pausar/continuar (SIGSTOP al árbol de procesos) y «Detener» para liberar memoria. En el pie de la barra lateral: sesiones abiertas, memoria y CPU; al pulsar, detalle por sesión con la app y el daemon. | M |
| ✅ | Tareas programadas | Tareas por proyecto que se ejecutan solas a su hora (una vez o con expresión de cron). Las crea el agente (`tly cron add`, skill `terminaly-schedule`); en el proyecto se ve su propósito y se activan, desactivan, ejecutan o eliminan. | M |
| ✅ | Tareas programadas en la web y en terminaly-server | En el navegador: reloj del proyecto y «Tareas programadas…» (activar, ejecutar, ver sesión, eliminar). Planificador, `tly cron` y skill portados al server. | M |
| ✅ | Ideas | Bandeja de ideas por proyecto (app, web y `tly idea`). «Pulir»: un modelo (`claude -p`) la convierte en un encargo editable, o pregunta. «Lanzar»: un agente en su worktree y rama `idea/…`, que hace commit y se detiene; se revisa con «Ver cambios». Se sigue desde la idea (un hilo: al modelo antes de lanzar, al agente después, que reanuda su conversación), se responden ahí las preguntas del modelo y se cierra con «Fusionar» o «Descartar». | L |
| ✅ | Dictado por voz en la web | Micrófono en la cabecera: se graba, un modelo de voz de OpenRouter (a elegir) lo pasa a texto y se escribe en el prompt de la sesión, sin Enter. Clave, modelo, idioma y «Probar voz» en la página. Necesita HTTPS o `localhost`. | M |
| ✅ | Dictado local con TinyASR | En la barra de grabación se elige OpenRouter o TinyASR: este transcribe en el Mac, gratis y sin clave (es, en, it, pt), tras descargar su modelo (34 MB). Falla más con jerga en inglés. | M |
| ✅ | Varias máquinas en la web | Menú de la cabecera: la misma página (o webapp) cambia entre varios Macs con Terminaly, sin mezclar nada entre ellos. Cada Mac permite la página de los demás en Ajustes → Web → Otras máquinas. Falta: avisos de las máquinas que no se están viendo y terminaly-server. | M |
| ✅ | Varias ventanas en la web | Una, dos o cuatro sesiones a la vez en el navegador de un ordenador, y columna «Abiertas» con todas las que están en marcha y su estado: clic o arrastrar para llevarlas a una ventana, ampliar una y volver. El móvil sigue igual. Falta: terminaly-server. | M |
| ✅ | Terminal sin proyecto | Un shell en la carpeta de usuario que no pertenece a ningún proyecto, en la app (⇧⌘T) y en la web («+» de la cabecera). Salen al final de la lista, en todos los espacios. Falta: terminaly-server. | S |
| ✅ | Passkeys en la web | Cada navegador guarda una clave propia que caduca y se puede revocar en Ajustes → Web, en vez de la contraseña. Opcional: una passkey (Face ID, Touch ID) además de la contraseña. Falta: probar en un iPhone y llevarlo a terminaly-server. | M |
| ✅ ★ | Espacios de trabajo en la web | Iconos y colores de la app al pie de la lista, barra lateral teñida, «Todos» por secciones plegables. Se crean espacios y se mueven proyectos (arrastrando o desde su menú) y la app lo aplica. Renombrar y eliminar espacios sigue solo en la app. | M |
| | Coste y tokens | Mostrar el coste y los tokens por sesión cuando el agente los reporte en sus hooks. | M |

## Infraestructura (continua)

- **Firma Developer ID y notarización**: elimina el aviso de Gatekeeper en la primera instalación. Necesita una cuenta de Apple Developer.
- **CI en GitHub Actions**: compilar y pasar el self-test en cada push; publicar la release desde CI.
- **Tests unitarios** del protocolo, de `PaneNode` y de la migración de `state.json`, además del self-test.
- **Versionado del protocolo** en el `hello`: si la app y el daemon no coinciden tras una actualización, avisar y ofrecer reiniciar el daemon cuando no tenga sesiones.
- **Actualizaciones delta** de Sparkle para descargas más pequeñas.
