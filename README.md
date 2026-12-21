# CallVote Manager

Suite SourceMod para gestionar votaciones en Left 4 Dead 2. El [core](docs/voting/README.md) intercepta las votaciones, captura el contexto de la sesión y expone el ciclo de vida a otros plugins.

| Componente | Función |
|---|---|
| [`callvote_manager`](docs/manager/README.md) | Reglas de votación y avisos a los jugadores. |
| [`callvote_log`](docs/database/README.md) | Registro de votaciones confirmadas en MySQL, PostgreSQL o SQLite. |
| [`callvote_kicklimit`](docs/restrictions/kick-limit.md) | Límite de frecuencia de solicitudes de votekick. |
| [`callvote_bans`](docs/restrictions/README.md) | Restricciones de voto, paneles y API de administración. |

## Instalación

Extrae el ZIP de [GitHub Releases](https://github.com/AoC-Gamers/CallVote-Manager/releases) en `left4dead2/` y conserva `addons/sourcemod/plugins/callvote/`.
Instala `callvote_core.smx` con `callvote_core.games.txt` y carga los módulos que necesites. Si instalaste `l4d2_votes.smx`, retíralo para evitar cargar dos proveedores. Consulta el [índice de documentación](docs/README.md)
para configurar cada componente o diagnosticar votaciones.

El Core 2.0 registra solo la biblioteca `callvote_core`. Cambia `sm_l4d2_votes_enable`
por `sm_callvote_core_enable` en los CFG. Actualiza los nativos y forwards de
`L4D2Votes_*` a `CallVoteCore_*` y recompila todos los consumidores.
La [guía de migración](docs/voting/README.md#instalación-coordinada) detalla
los cambios en las consultas de contexto y el gamedata.

Para MySQL o PostgreSQL, ejecuta los scripts de los plugins que uses en
`addons/sourcemod/configs/sql-init-callvote/mysql/` o `pgsql/` antes de cargarlos.
SQLite crea sus tablas automáticamente. Consulta la [configuración de bases de datos](docs/database/README.md).

Si usas el registro de votaciones, retira `callvote_sql.smx` antes de cargar
`callvote_log.smx` para evitar registros duplicados. Sigue la [guía de migración](docs/database/README.md#migración-a-callvote_log)
para actualizar el CFG y los comandos.

Si actualizas Bans, retira `callvote_bans_adminmenu.smx` antes de cargar el nuevo
`callvote_bans.smx`. Actualiza `callvote_bans.phrases.txt` y traslada los
[ajustes del menú](docs/restrictions/README.md#actualización) a la configuración de Bans.

## Licencia

El código y los aportes originales de lechuga se distribuyen bajo [GPL-3.0-only](LICENSE). Las atribuciones y los términos de terceros se recogen en [NOTICES.md](NOTICES.md).
