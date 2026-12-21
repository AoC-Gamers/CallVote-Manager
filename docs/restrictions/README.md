# CallVote Bans

`callvote_bans.smx` aplica restricciones por tipo de votación a través de
`callvote_core`, las guarda por AccountID e incluye los
[paneles administrativos](../../addons/sourcemod/scripting/callvote_bans/adminmenu.sp).
Otros plugins pueden seguir usando la API pública de Bans.

## Actualización

1. Retira `callvote_bans_adminmenu.smx` y cualquier instrucción que lo cargue
   para evitar registrar dos veces los comandos y la categoría.
2. Instala `callvote_bans.smx` y actualiza `callvote_bans.phrases.txt`. Este archivo
   incluye los textos del menú. Si personalizaste `callvote_bans_adminmenu.phrases.txt`,
   traslada tus cambios al archivo unificado antes de retirar el anterior.
3. Si usabas `cfg/sourcemod/callvote_bans_adminmenu.cfg`, traslada los ajustes
   a `cfg/sourcemod/callvote_bans.cfg`. Combina los bits de `sm_cvbam_debug_mask`
   con `sm_cvb_debug_mask`. El menú utiliza Core (1) y Commands (8).

Con `sm_cv_log_mode 2`, Bans escribe en `logs/callvote_bans.log`.
En `sm_cvb_debug_mask` puedes combinar Core (1), SQL (2), Cache (4) y Commands (8).
El valor `255` sigue activando todas las categorías.

## Comandos y API

- Los comandos de administración son `sm_cvb_ban`, `sm_cvb_unban` y `sm_cvb_status`.
- Los paneles se abren con `sm_cvb_ban_panel`, `sm_cvb_unban_panel` y
  `sm_cvb_status_panel`. Conservan los permisos de ban, unban y administrador
  genérico, respectivamente.
- `sm_cvb_reason` envía un motivo, `sm_cvb_panel_abort` cancela la captura
  y `sm_cvb_panel_status` muestra el estado de las integraciones y del panel.
- La API mantiene `CVB_HasActiveRestriction`, `CVB_GetPlayerRestrictionMask`,
  `CVB_RestrictPlayer`, `CVB_RemoveRestriction` y `CVB_GetRestrictionInfo`.

## Dependencias y carga

Bans detecta las bibliotecas disponibles en `OnAllPluginsLoaded` y atiende
las altas y bajas posteriores. Con `adminmenu` disponible registra la categoría
en el menú de SourceMod. Si la biblioteca aparece más tarde, Bans comprueba el
menú en el siguiente frame. Los comandos de panel funcionan también sin ella.

Cuando `l4d2_commcore` está listo, el panel recibe el motivo a través de
`L4D2Comm_OnChatMessage`. En los demás casos lo captura en `OnClientSayCommand`.
El panel consume la entrada incluso si es inválida para evitar que se publique.
También admite `cancel` y `!cancel`.

Bans precarga las restricciones de los jugadores conectados al establecer la
conexión con MySQL o PostgreSQL. Las conversiones de identidad se ejecutan localmente con
SteamIDTools. SteamID64 sigue las mismas comprobaciones de autorización
e identidad que los demás formatos.

## Contrato con el Core

- `PreStart` decide sin enviar chat ni emitir `CVB_OnVoteBlocked` todavía.
- El AccountID capturado por el Core debe coincidir con el del iniciador actual.
  Si falta la identidad, cambia la conexión o no se puede validar el estado,
  Bans veta la solicitud y distingue ese fallo de una restricción confirmada.
- Bans conserva únicamente el veto pendiente y los detalles que lo causaron.
  `Blocked` presenta ese veto si coinciden sesión, identidad y motivo canónico.
  Otro motivo canónico descarta la presentación de Bans.
- Antes de notificar se revalidan los seriales de conexión y AccountID del
  iniciador y objetivo. El forward propio conserva su firma; un client que ya
  no representa la conexión capturada se entrega como 0. Los duplicados no
  repiten la notificación.
- `End`, fin de mapa, cambio de habilitación y descarga del Core limpian el veto.
  Esto no es un historial de votaciones ni añade persistencia al Core.
## Vigencia de las restricciones

Con MySQL o PostgreSQL, Bans agrupa las cuentas conectadas en una consulta asíncrona cada
segundo. También solicita la precarga al entrar jugadores. Solo mantiene un lote
en curso y omite las consultas sin jugadores. El resultado vale dos segundos
desde el envío, incluso si la cuenta no tiene restricciones. Una sanción o
retirada en otro servidor puede tardar hasta ese límite en afectar las votaciones.
Un error de consulta invalida los resultados del lote. Si falta un resultado vigente,
el jugador debe volver a solicitar la votación cuando se recupere la validación.

El callback comprueba conexión SQL, serial del jugador y AccountID. Las escrituras
locales confirmadas actualizan la cuenta de inmediato y descartan cualquier lectura
anterior pendiente para esa conexión. Los cambios de mapa, las desconexiones y la
desactivación del plugin invalidan el estado correspondiente.

`sm_cvb_sql_config` selecciona la entrada de `databases.cfg` (por defecto
`callvote`). Durante la conexión y la comprobación de las columnas se bloquean
las solicitudes y las mutaciones. Si la entrada está vacía, falta o falla la
conexión inicial, Bans usa la base SQLite local `callvote_bans`. Si una conexión
remota funciona pero el esquema es incompatible, la validación queda bloqueada.
Aplica el [script del motor](../database/README.md) antes de volver a cargar Bans.
Con SQLite, `sm_cvb_memory_cache 1` permite reutilizar restricciones activas.
Con `0` se consulta SQLite en cada validación. Este ajuste no deshabilita los
resultados temporales de MySQL y PostgreSQL, necesarios para decidir sin bloquear el servidor.

## Paneles administrativos

`CVB_HasActiveRestriction(client, mask)` permite obtener la máscara en la misma
consulta. El segundo parámetro es opcional. Un resultado verdadero con máscara
cero significa que no se pudo validar la cuenta. El menú lo indica como
«Sin verificar». Actualiza las traducciones junto con los plugins.

Los paneles conservan `userid` y AccountID del objetivo y comprueban ambos antes
de enviar una mutación. Cada selección comprueba que Bans siga habilitado y revalida los permisos
actuales del administrador, incluidos los overrides de comandos. La desconexión del administrador, el cambio de mapa y la desactivación de Bans
descartan los datos pendientes.

Los natives de restricción y eliminación devuelven aceptación de la solicitud.
Los paneles usan las mismas funciones internas que esos nativos y presentan
la operación como **solicitud aceptada**. Bans comunica el resultado al completar
la escritura en SQLite, MySQL o PostgreSQL. La solicitud SQL captura el
AccountID del administrador; una desconexión antes de completar la persistencia
no cambia esa autoría a consola en el cache ni en los detalles.

## Modelo

El plugin sigue el [contrato de identidad del core](../voting/README.md#contrato-de-identidad)
y las mismas reglas que el resto de la suite:

- `AccountID` como identidad interna
- `SteamID2` solo para presentacion
- `SteamID64` persistido en MySQL y PostgreSQL para lectura externa y analitica
- SQLite local creado automaticamente por el plugin

Las conversiones offline usan `steamidtools.inc` y `steamidtools/commands.inc`.

## Flujo

- `CallVoteCore_OnRequest_Pre` es el punto de validacion del runtime
- `CallVoteCore_OnRequest_Post` permite observar rechazos desde el contrato comun del core
- La resolución de la solicitud libera el veto pendiente asociado a su ID
- los comandos administrativos usan un flujo unico para targets conectados e identidades offline
- SQLite ejecuta mutaciones en el mismo hilo del plugin
- MySQL y PostgreSQL ejecutan mutaciones y lecturas administrativas asíncronas
- el cache en memoria es solo un acelerador del runtime; la fuente de verdad es la base activa

```mermaid
flowchart TD
    A[CallVoteCore_OnRequest_Pre] --> B[Validar callerAccountId capturado por el Core]
    B --> C[Validar estado remoto vigente o consultar SQLite local]
    C --> D{Restriccion activa?}
    D -- Si --> E[Fijar bloqueo pendiente y rechazar]
    D -- No --> F{Error backend?}
    F -- Si --> G[Fijar bloqueo pendiente y fail-closed]
    F -- No --> H[Permitir voto]
```

```mermaid
flowchart LR
    Runtime[Runtime del plugin]
    Cache[Memory cache]
    SQLite[SQLite]
    Remote[MySQL o PostgreSQL]
    AdminMenu[Paneles integrados de Bans]

    Runtime --> Cache
    Runtime --> SQLite
    Runtime --> Remote
    AdminMenu --> Runtime
```

```mermaid
flowchart TD
    A[Comando admin] --> B[Parseo de identidad]
    B --> C{Target conectado?}
    C -- Si --> D[Resolver AccountID localmente]
    C -- No --> E{Formato offline resolvible?}
    E -- Si --> F[Resolver offline]
    E -- No --> I[Abortar]
    D --> K[Mutacion o lookup]
    F --> K
    K --> L[SQLite local o consulta remota asíncrona]
    L --> M[Actualizar memory cache]
```

Consulta también el [límite de votekick](kick-limit.md).
