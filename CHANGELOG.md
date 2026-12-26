# Changelog

## Unreleased

### Añadido

- PostgreSQL (`pgsql`) en Bans 2.2.0, KickLimit 1.7.0 y Call Vote Log 1.1.0. El ZIP incluye los scripts de inicialización de PostgreSQL y SQLite junto con los de MySQL.

- Firmas de Windows x86 para los seis hooks de CVoteController en el gamedata compartido. Validación estática en 2.2.4.3.

- El código propio de lechuga se ofrece bajo GPL-3.0-only. El ZIP incluye el texto de la licencia y los avisos de terceros.

### Corregido

- Manager 2.2.4 libera los recursos de Localizer al descargarse aunque no haya esperado la señal de otro plugin o ya la haya recibido.

### Cambiado

- La biblioteca pasa de `l4d2_votes` a `callvote_core`. Los nativos y forwards usan `CallVoteCore_*`. Recompila todos los consumidores, instala el nuevo `callvote_core.games.txt` y cambia `sm_l4d2_votes_enable` por `sm_callvote_core_enable` en los CFG. Consulta la [migración del Core](docs/voting/README.md#instalación-coordinada).

- Se retiraron `CallVoteEndReason`, `CVLogMask_Identity`, `CVLogMask_Forwards` y `CVLogMask_Session` de `callvote_stock.inc`. Los consumidores del final de una votación deben usar `CallVoteCoreResult` de `callvote_core.inc`. Los valores de depuración 16, 32 y 64 quedan reservados. Las demás máscaras conservan sus valores, incluidos Localization (128) y All (255).

- `GetVoteFlag()` calcula el bit de cada tipo de voto y devuelve `VOTE_NONE` para índices fuera de rango. `CallVoteLogger` conserva las ConVars de diagnóstico y escribe siempre la etiqueta entre corchetes. Si la etiqueta está vacía, escribe `[]`. El tester conserva su modo independiente y usa `IsDebugEnabled()` para comprobar la máscara. Call Vote Log reutiliza `CVLogMask_SQL`.

- `callvote_sql` pasa a llamarse `callvote_log`. Retira el binario anterior, renombra el CFG opcional y cambia el prefijo de las ConVars y los comandos de `sm_cvs_` a `sm_cvl_`, salvo el modo de diagnóstico compartido. Se conserva la tabla `callvote_log`.

- Los scripts de `sql-init-callvote/` toman el nombre de la tabla en los tres motores. Actualiza las rutas de instalación a `callvote_bans.sql`, `callvote_kicklimit.sql` y `callvote_log.sql`.

- Bans respeta la base SQLite seleccionada en `sm_cvb_sql_config`. Para conservar las restricciones locales existentes usa la base `callvote_bans` o deja vacía la ConVar. KickLimit calcula la ventana de 24 horas con el reloj del servidor de juego.

- Core 2.0 reemplaza las salidas individuales de `CallVoteCore_GetRequest` y `CallVoteCore_GetVote` por `CallVoteCoreRequest` y `CallVoteCoreInfo`. El compilador añade el tamaño en celdas. Actualiza el Core y los consumidores recompilados en conjunto.
- Se corrigió un cierre de SRCDS al llegar al final del iterador de plugins en SourceMod 1.12 durante la primera solicitud de voto.

- Core y Manager dejan de incluir SteamIDTools. Los consumidores que usen sus funciones deben incluir `steamidtools`, `steamidtools/clients` o `steamidtools/commands` directamente.
- Manager detecta `builtinvotes` con el nombre que registra la extensión y permite su ausencia al cargar. Bans utiliza la interfaz CommCore 0.3.0.
- Bans y Manager usan Localizer 0.96 con el `StringMap` de SourceMod. Manager cierra el localizador al descargarse. Se actualizaron los includes de Colors, BuiltinVotes y Left 4 DHooks y se retiraron Confogl y System2 del árbol de compilación.

- Bans precarga las restricciones MySQL en lotes asíncronos de jugadores conectados. Los resultados caducan a los dos segundos. Ante un estado sin validar, se veta la solicitud. `sm_cvb_memory_cache` controla la reutilización de restricciones SQLite.
- Bans incorpora los paneles administrativos. Antes de actualizar, retira `callvote_bans_adminmenu.smx` y migra `sm_cvbam_debug_mask` a `sm_cvb_debug_mask` en `callvote_bans.cfg`. Los paneles escriben en el log de Bans.
- KickLimit agrupa el trabajo pendiente en el siguiente frame.
- Las traducciones del menú se integran en `callvote_bans.phrases.txt`, incluida la etiqueta de cuentas sin verificar. `CVB_HasActiveRestriction` acepta una máscara de salida opcional.
- Core conserva los callbacks de políticas y respeta el primer veto. Manager reutiliza la validación del iniciador. Call Vote Log valida los comandos asíncronos con un contexto común.

- Manager, KickLimit y Call Vote Log cargan las traducciones con `LoadTranslations` y mantienen el error por archivos ausentes. Se retiraron `FormatDuration` y las funciones auxiliares de rutas que dejaron de usarse.

- `CallVoteLogger` ahora es un `enum struct`. Declara la variable sin `new`, llama a `Init()` y elimina el `delete` del logger. El logger calcula las rutas al iniciar y comprueba la máscara con `IsDebugEnabled()`. SourceMod prepara el directorio `logs/` al iniciar. Retira las llamadas a `EnsureLogFolder()` y las referencias a `CALLVOTE_LOG_FOLDER` de los consumidores externos. Call Vote Log usa el mismo logger. El modo normal escribe en `logs/callvote.log`. Los archivos de depuración de cada plugin se guardan directamente en `logs/` como `callvote_manager.log` o `callvote_log.log`. Actualiza las rutas de monitoreo. Los archivos existentes se conservan en su ubicación original.

- Manager, Bans, KickLimit y Call Vote Log registran directamente la ConVar compartida `sm_cv_log_mode`. Retira `sm_cvl_log_mode` de los CFG. El tester conserva `sm_cvt_log_mode` independiente. Se eliminó `CallVoteEnsureLogModeConVar` del include.

- Manager, Bans, KickLimit y Call Vote Log solo ejecutan sus CFG si existen en `cfg/sourcemod/`. Ya no los crean. Para conservar ajustes personalizados, traslada los archivos `callvote_*.cfg` de la subcarpeta `callvote/` o combina sus ajustes si ya existen en destino. Los plugins externos que usaban `CallVoteAutoExecConfig` deben llamar a `AutoExecConfig`.

- Manager selecciona la dificultad y el tipo de reinicio una vez por anuncio y traduce para cada jugador. Bans usa las frases de `callvote_bans.phrases.txt` cuando falta una etiqueta de Valve. Actualiza ese archivo junto con el plugin.

- Call Vote Core y la sonda validan seis firmas, las propiedades de
  `CVoteController` y los hooks de DHooks sin fijar el CRC del servidor.
  Actualiza el Core junto con `callvote_core.games.txt`.

- Call Vote Core vuelve a distribuirse como `callvote/callvote_core.smx` con
  `AoC-gamers` como autor de Core y Manager. Retira `l4d2_votes.smx` si instalaste esa versión.
- El include público vuelve a llamarse `callvote_core.inc`. Para recompilar
  los consumidores, usa `#include <callvote_core>`.
- La API `callvote_core` distingue la solicitud del voto confirmado. Actualiza
  los consumidores junto con el proveedor y su gamedata.

### Desarrollo

- Se retiró la copia local del catálogo de eventos de L4D2.

- En Linux local, `make deps-smx` reutiliza paquetes de SourceMod de la caché compartida si el servidor confirma el ETag y el SHA-256 local coincide. Cada proyecto conserva su propia copia de los compiladores y los includes.

- El ZIP instalable se valida mediante Make y excluye los diagnósticos y los manifiestos del build.
