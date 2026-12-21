# Persistencia SQL

## Instalación

Selecciona el motor en `addons/sourcemod/configs/databases.cfg`. Los tres
plugins usan la entrada `callvote` por defecto y permiten elegir conexiones
independientes. Cada plugin necesita únicamente su tabla.

| Plugin | ConVar de conexión | Tabla | MySQL | PostgreSQL | SQLite |
| --- | --- | --- | --- | --- | --- |
| `callvote_log` | `sm_cvl_config` | `callvote_log` | [mysql](../../addons/sourcemod/configs/sql-init-callvote/mysql/callvote_log.sql) | [pgsql](../../addons/sourcemod/configs/sql-init-callvote/pgsql/callvote_log.sql) | [sqlite](../../addons/sourcemod/configs/sql-init-callvote/sqlite/callvote_log.sql) |
| `callvote_kicklimit` | `sm_cvkl_sql_config` | `callvote_kicklimit` | [mysql](../../addons/sourcemod/configs/sql-init-callvote/mysql/callvote_kicklimit.sql) | [pgsql](../../addons/sourcemod/configs/sql-init-callvote/pgsql/callvote_kicklimit.sql) | [sqlite](../../addons/sourcemod/configs/sql-init-callvote/sqlite/callvote_kicklimit.sql) |
| `callvote_bans` | `sm_cvb_sql_config` | `callvote_bans` | [mysql](../../addons/sourcemod/configs/sql-init-callvote/mysql/callvote_bans.sql) | [pgsql](../../addons/sourcemod/configs/sql-init-callvote/pgsql/callvote_bans.sql) | [sqlite](../../addons/sourcemod/configs/sql-init-callvote/sqlite/callvote_bans.sql) |

Para MySQL y PostgreSQL ejecuta el script del motor en la
base elegida antes de cargar los plugins. En PostgreSQL usa un esquema
visible en el `search_path` de la conexión. La cuenta de los plugins necesita
acceso a las tablas y a las secuencias de los identificadores. El comando
`sm_cvl_truncate` requiere además permiso de vaciado.

Ejemplo de entrada para PostgreSQL dentro de `Databases` en `databases.cfg`.

```text
"callvote"
{
    "driver"    "pgsql"
    "host"      "127.0.0.1"
    "port"      "5432"
    "database"  "callvote"
    "user"      "callvote"
    "pass"      "<contraseña>"
}
```

Con `"driver" "sqlite"` basta con indicar `"database"` y el nombre local sin
extensión. SQLite crea tablas e índices al iniciar. Los scripts permiten
prepararlos de antemano. Para seguir usando las restricciones locales de Bans
selecciona `"database" "callvote_bans"` en su entrada o deja vacía
`sm_cvb_sql_config`. Consulta el [comportamiento de respaldo de Bans](../restrictions/README.md).

Los scripts crean objetos ausentes y conservan las filas existentes. Cambiar
el motor o el nombre de la base no traslada el historial ni las restricciones.
Al conectar, cada plugin comprueba las columnas que necesita en la base remota.

## Registro de votaciones

`callvote_log` es opcional y requiere la biblioteca `callvote_core` de
`callvote_core.smx`. Gestiona el registro de inicios en `callvote_log`.

Consume exclusivamente `CallVoteCore_OnStarted_Post` y consulta la instantanea publica del
core. Registra una fila por votacion confirmada, con fecha de inicio, tipo,
AccountID del iniciador y del objetivo. MySQL y PostgreSQL conservan también los SteamID64
derivados localmente de los AccountID capturados; SQLite mantiene el esquema
local minimo existente.
La identidad del objetivo no se vuelve a resolver usando su slot conectado.

Solicitudes bloqueadas, rechazadas por el motor o expiradas sin inicio no
producen filas. Este satelite conserva el registro de inicios existente: no
almacena resultados, mapas ni historial de votantes. La futura analitica de
BanSystem puede consumir `Start`, `BallotCast` y `End` desde su propio satelite.

Las consultas y el bootstrap SQLite usan el worker SQL. Los callbacks de una
configuracion anterior se descartan mediante una generacion de conexion;
las respuestas administrativas usan `userid` para evitar reutilizacion de
slots. Los handles recibidos en callbacks se comparan con
`Database.IsSameConnection`, no por igualdad del identificador del handle.

Si la base no esta lista, se emite un error de registro y se omite esa fila.
No existe cola durable ni recuperacion de votaciones anteriores a la carga del
satelite. Un fallo SQL no decide si una votacion puede comenzar.

## Identidad persistida

El registro usa los AccountID capturados por el
[contrato de identidad del core](../voting/README.md#contrato-de-identidad).
Las representaciones Steam se derivan en el satelite:

| Columna de `callvote_log` | SQLite | MySQL y PostgreSQL |
|---|---|---|
| `caller_account_id` | Identidad del iniciador. | Identidad del iniciador. |
| `target_account_id` | Identidad del objetivo, 0 si no corresponde o no esta disponible. | Identidad del objetivo, 0 si no corresponde o no esta disponible. |
| `caller_steamid64` | No se almacena. | Representacion derivada para analitica externa. |
| `target_steamid64` | No se almacena. | Representacion derivada para analitica externa. |

`SteamID2` se utiliza para presentacion; no es una clave persistente del registro.
`client` y `userid` sirven al runtime y a las respuestas diferidas, mientras que
las filas se asocian a jugadores mediante AccountID. La persistencia de cuotas
y restricciones pertenece a [Kick Limit](../restrictions/kick-limit.md) y
[Bans](../restrictions/README.md), respectivamente.

## Configuracion

El plugin ejecuta `cfg/sourcemod/callvote_log.cfg` solo si existe. No lo crea automáticamente.

| ConVar | Predeterminado | Uso |
|---|---|---|
| `sm_cvl_log_flags` | `0` | Tipos que se persisten: dificultad=1, reinicio=2, kick=4, campaña=8, lobby=16, capitulo=32, AllTalk=64; todos=127. |
| `sm_cvl_config` | `callvote` | Entrada de `databases.cfg`. |
| `sm_cv_log_mode` | `0` | Diagnóstico compartido con Manager, Bans y KickLimit (apagado=0, normal=1, debug=2). |
| `sm_cvl_debug_mask` | `0` | Detalle de almacenamiento=1, SQL=2, ambos=3. |

Call Vote Log usa `CallVoteLogger`. Las rutas son relativas a la raíz activa de SourceMod (`Path_SM`).

- Con `sm_cv_log_mode 1`, la conexión lista y los votos registrados se anotan en `logs/callvote.log` con la etiqueta `[CVL]`.
- Con `sm_cv_log_mode 2`, el diagnóstico se escribe en `logs/callvote_log.log`. La máscara `1` incluye la conexión y las operaciones administrativas. La máscara `2` incluye las consultas y el registro de votos. Usa `3` para ambas categorías. Con `0` no se escribe el archivo de depuración.

El modo de diagnóstico no cambia qué votos se guardan en la base de datos. Esa selección depende de `sm_cvl_log_flags`. Los errores enviados a SourceMod siguen visibles aunque el diagnóstico esté desactivado.

Para persistir solo kicks, configurar `sm_cvl_log_flags 4`. Para todos los tipos,
usar `127`. La conexion se reconcilia despues de ejecutar la configuracion y
cuando cambian su entrada o los flags. Deshabilitar los flags cierra la conexion.

## Administracion

| Comando | Permiso | Uso |
|---|---|---|
| `sm_cvl_stats` | Generic | Total de registros y distribucion por tipo. |
| `sm_cvl_cleanup [dias]` | Root | Elimina registros anteriores al plazo; predeterminado 30, rango 1–365. |
| `sm_cvl_truncate confirm` | Root | Elimina todos los registros de la tabla. |

Los comandos destructivos conservan su alcance explicito sobre `callvote_log`.
El vaciado exige el argumento `confirm`.

## Migración a callvote_log

1. Descarga y retira `callvote_sql.smx` antes de cargar `callvote_log.smx`. Si ambos registran la misma votación, se duplican las filas.
2. Instala `callvote_core.smx` y `callvote_log.smx` de la misma versión de la suite, junto con `callvote_log.phrases.txt` y `callvote_common.phrases.txt`.
3. Si usas `cfg/sourcemod/callvote_sql.cfg`, renómbralo a `callvote_log.cfg` en esa carpeta. Si el destino ya existe, combina los ajustes.
4. Retira `sm_cvs_log_mode` o `sm_cvl_log_mode` de los CFG. Configura `sm_cv_log_mode` en un solo lugar para evitar que un plugin sobrescriba el valor de los demás. El tester conserva su propia ConVar `sm_cvt_log_mode`.
5. Para el resto de las ConVars y los comandos, sustituye `sm_cvs_*` por `sm_cvl_*` en los CFG, scripts y permisos de administración. Conserva el valor de `sm_cvl_log_flags` para registrar los mismos tipos de voto. El valor predeterminado `0` desactiva el registro en la base de datos.

Si todavía usas una versión de Core con registro integrado, actualiza Core y
traslada `sm_cvc_sql_log_flags` y `sm_cvc_sql_config` a `sm_cvl_log_flags` y
`sm_cvl_config` en el CFG del plugin. Retira los ajustes SQL del CFG de Core
y sustituye los comandos `sm_cvc_sql_*` por `sm_cvl_*`.

Se conservan la tabla `callvote_log`, sus registros y la entrada `callvote` de
`databases.cfg`. El cambio de nombre no requiere migrar datos. Si monitorizas
`logs/callvote/sql.log`, actualiza las rutas según el modo de diagnóstico.
El plugin deja intacto el archivo anterior.
