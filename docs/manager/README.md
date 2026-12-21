# CallVote Manager

Satélite opcional de política y mensajes sobre `callvote_core`.
Manager 2.2.2 no mantiene historial, no escribe SQL y no produce el lifecycle.
El contrato compartido pertenece a [`callvote_core.inc`](../../addons/sourcemod/scripting/include/callvote_core.inc).

## Flujo

| Callback del core | Responsabilidad de Manager |
|---|---|
| `CallVoteCore_OnRequest_Pre` | Evaluar reglas, guardar el motivo local y vetar con `Plugin_Handled` si corresponde. |
| `CallVoteCore_OnRequest_Post` | Dar feedback para un veto propio asociado al ID de solicitud. |
| `CallVoteCore_OnStarted_Post` | Registrar el inicio confirmado, preparar el progreso y anunciar la votación. |
| `CallVoteCore_OnBallot_Post` | Presentar respuestas observadas del motor dentro de la sesión confirmada. |
| `CallVoteCore_OnEnded_Post` | Liberar el contexto del voto confirmado. |

Manager usa el inicio confirmado para anunciar el voto y activar su cooldown.
El Core termina la evaluación con el primer veto. Manager muestra su motivo
cuando recibe el resultado de la solicitud que vetó.

El primer sí del iniciador se omite del progreso porque el anuncio ya lo
presenta. La omisión también se aplica con el progreso desactivado y conserva
el conteo del Core. El no inicial del objetivo de un kick se presenta como
cualquier otra papeleta observada. Manager valida el AccountID del votante y
usa el equipo actual del cliente conectado para el mensaje. Los mensajes
llegan a todos los jugadores humanos.

## Política

- No iniciar votaciones como espectador.
- Respetar ConVars del motor para dificultad, reinicio, kick y campaña; Manager
  controla lobby, capítulo y AllTalk mediante sus propias ConVars.
- Aplicar la [matriz por modo base](../voting/by-mode.md), también a mutaciones,
  consultando `L4D_GetGameModeType()` al evaluar cada solicitud. Una base
  desconocida se entrega a las comprobaciones del motor.
- Rechazar cambios a la dificultad que ya está activa.
- Validar el objetivo del kick, equipo e inmunidades configuradas.
- Consultar los permisos administrativos actuales en cada evaluación. No hay
  una caché que sobreviva a cambios de permisos.
- Esperar al menos 5,5 segundos desde el último inicio confirmado que Manager
  observó estando habilitado, o más si `sv_vote_creation_timer` lo exige.
  El primer voto del mapa no recibe un cooldown artificial. El plazo anunciado
  se redondea hacia arriba.
- Si BuiltinVotes está disponible y su soporte está activado, respetar una
  votación activa y el plazo de `CheckBuiltinVoteDelay()`.

Las comprobaciones propias complementan las del motor; aprobar en Manager no
asegura que el motor admita la solicitud. La matriz documenta las cuatro bases
acordadas, sin inspección adicional de propiedades de cada mutación.
Las ConVars del motor de L4D2 se consideran presentes: Manager obtiene sus
handles al iniciar y consulta sus valores sin comprobar de nuevo su existencia.

## Configuración

El plugin ejecuta `cfg/sourcemod/callvote_manager.cfg` solo si existe. No lo crea automáticamente.

| ConVar | Por defecto | Uso |
|---|---|---|
| `sm_cvm_enable` | `1` | Política y mensajes. Cambiarla limpia el contexto de UX; habilitar a mitad de un voto no reconstruye su inicio. |
| `sm_cvm_announcer` | `1` | Anunciar inicios confirmados. |
| `sm_cvm_progress` | `1` | Mostrar respuestas. |
| `sm_cvm_progress_anonymous` | `0` | Mostrar equipo y respuesta sin nombre. |
| `sm_cvm_builtin_vote` | `1` | Respetar el bloqueo y cooldown de BuiltinVotes. |
| `sm_cvm_lobby`, `sm_cvm_chapter`, `sm_cvm_all_talk` | `1` | Permitir esos tipos cuando corresponden al modo base. |
| `sm_cvm_admin_immunity` | vacío | Cualquier flag administrativo otorga inmunidad; con flags explícitos basta coincidir con uno. Root siempre coincide. Un iniciador con permiso de kick puede votar contra ese objetivo. |
| `sm_cvm_stv_immunity`, `sm_cvm_self_immunity`, `sm_cvm_bot_immunity` | `1` | Inmunidad SourceTV, kick propio y bots. |
| `sm_cvm_debug_mask` | `0` | Core=`1`, Localization=`128`, ambos=`129`. |

`sm_cv_log_mode` es la configuración de logging compartida. El log debug de
Manager reside en `addons/sourcemod/logs/callvote_manager.log`, según
la raíz SourceMod activa. SourceMod prepara el directorio de registros al iniciar. Las traducciones y los comandos de registro pertenecen a
[`callvote_log`](../database/README.md).

## Dependencias y seguridad de contexto

Manager necesita el core y Left4DHooks. Confogl no es una dependencia de Manager.
Manager detecta la extensión opcional BuiltinVotes con
`LibraryExists("builtinvotes")` en `OnAllPluginsLoaded` y actualiza su estado
cuando la biblioteca se registra o se retira. Si está disponible y
`sm_cvm_builtin_vote` está habilitado, comprueba la votación activa y los
segundos de espera para informar al jugador.
La carga tardía no reconstruye una votación previa.

Los mensajes diferidos validan el AccountID del snapshot y los rechazos conservan
seriales de cliente, evitando atribuir mensajes a otra persona que reutilice el
slot. Desconexión, cambio de mapa, final de sesión y cambios de enable limpian el
contexto aplicable. Esto es contexto transitorio de UX; no es historial de votos.

Cada destinatario recibe traducción de Valve cuando existe, o una frase del
plugin en español/inglés. Si falta el nombre traducido de campaña, capítulo o
dificultad, se conserva el código recibido. Un destinatario sin traducción no
queda sin anuncio aunque otro sí tenga una traducción.

## Validación y despliegue

La suite de cinco plugins compila sin advertencias con SourceMod Linux 1.12.0.7268.
Una prueba aislada de los callbacks de Manager verificó 36 comprobaciones:
disponibilidad de BuiltinVotes, cooldown, rechazo canónico, activación,
reutilización de slots, limpieza y la matriz de 28 combinaciones modo/tipo.
La prueba empleó adaptadores de clientes, motor y core; no ejecutó votaciones
reales ni instaló el nuevo Manager en DEV. El helper se retiró y se verificó la
lista de plugins original.

Para la comprobación de juego pendiente, instalar el core y Manager coordinados
con las frases correspondientes, iniciar un voto permitido y uno rechazado,
responder F1/F2 y verificar que fuera de una votación no aparece progreso.
Comprobar también `sm_cvm_enable 0` y anuncios/progreso por separado. Call Vote Log continúa
como satélite opcional independiente.
