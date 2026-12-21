# Core de votaciones L4D2 en SourcePawn

El Core y la [sonda del controlador](../diagnostics/native-vote-probe.md)
comparten [la instalación de detours](../../addons/sourcemod/scripting/callvote_core/detours.sp).
El gamedata identifica seis símbolos de `server` por nombre. El CRC de la
biblioteca puede cambiar entre actualizaciones.

1. En `AskPluginLoad2`, el Core resuelve las seis direcciones. Todas deben existir
   y ser distintas antes de registrar los nativos y la biblioteca.
2. En `OnPluginStart`, el Core exige mensajes BitBuf distintos para `VoteStart`,
   `VotePass` y `VoteFail`. Los dos plugins comprueban que el índice de asunto,
   el equipo y los tres conteos sean propiedades de red enteras.
3. DHooks prepara seis detours `thiscall` con el controlador como entidad. Los
   tipos de retorno y los parámetros se definen en SourcePawn junto a los
   callbacks. El Core instala seis hooks previos y tres posteriores. Si falla
   alguno, desmonta los activos en orden inverso y libera los seis handles.
4. El Core observa los mensajes una vez instalados todos los detours. La
   descarga retira los hooks y SourceMod libera los escuchadores de mensajes.

La resolución de símbolos y la activación de DHooks comprueban la interfaz
disponible. Un cambio de comportamiento del motor que conserve los mismos
símbolos requiere repetir la prueba de votación.

## Responsabilidades

El Core es un plugin SourcePawn. Usa DHooks para observar el controlador
de votación de L4D2, mantiene las solicitudes y votaciones en curso y
publica su ciclo de vida. Así, el código que asigna la identidad de una
votación también observa los cambios que la hacen empezar, avanzar y terminar.
Una extensión propia se reconsiderará si la traza muestra una limitación
concreta de DHooks al observar ese flujo.

- **L4D2** valida las reglas del juego, registra las papeletas y ejecuta las
  acciones aprobadas.
- **El Core** captura el contexto de esas operaciones, aplica el veto
  de los plugins en el punto previo pactado y emite una secuencia coherente.
- **Los plugins SourcePawn** deciden inmunidades y límites, muestran avisos
  y se encargan de las restricciones, las estadísticas y la persistencia.

La versión mayor entrega una biblioteca nueva y sus consumidores
recompilados. El proveedor conserva el nombre `callvote_core.smx`. Los nombres públicos son `callvote_core`
para la biblioteca y `callvote_core.inc` para su include público.

## Solicitudes, votaciones e identidad

Una **solicitud** representa un intento observado antes de que el motor lo
resuelva. Tiene un `requestId`, la acción solicitada, el argumento y el contexto
capturado del iniciador y el objetivo, cuando corresponda. Una **votación**
recibe un `voteId` cuando el controlador confirma que empezó. Un voto
iniciado por el juego puede tener `requestId = 0`.

El Core asigna IDs positivos y únicos durante una carga del plugin.
Internamente, cada voto se vincula a la instancia del controlador mediante su referencia de entidad. El Core cierra los votos pendientes al finalizar el mapa. Si se reutiliza un controlador, una notificación
pendiente conserva el ID anterior. Los consumidores usan los IDs solo como
referencias de ejecución y asignan sus propias claves al persistir datos.

Los participantes se capturan con userid y AccountID. Para devolver un
`client` vivo, el Core resuelve el userid y verifica que el slot corresponda
a esa misma conexión. El AccountID conserva los 32 bits en la celda
SourcePawn. Cero significa identidad ausente. Los satélites se encargan de
las conversiones a otras formas de SteamID y de su representación en SQL.

## API SourcePawn

| Forward | Contrato |
|---|---|
| `CallVoteCore_OnRequest_Pre(requestId)` | Único punto de decisión síncrono, antes de que la solicitud cambie el estado del juego. `Plugin_Continue` permite que el motor la evalúe. `Plugin_Handled` o `Plugin_Stop` la vetan. |
| `CallVoteCore_OnRequest_Post(requestId, outcome, voteId)` | Un resultado por solicitud. Estados `Accepted`, `RejectedByGame`, `BlockedByPlugin` y `Unconfirmed`. Solo `Accepted` tiene `voteId`. El rechazo del motor requiere una señal verificada. |
| `CallVoteCore_OnStarted_Post(voteId, requestId)` | El controlador confirmó el inicio. Se emite una vez, incluso para un voto que nace en el juego. |
| `CallVoteCore_OnBallot_Post(voteId, client, accountId, choice)` | El controlador registró una papeleta. Incluye la inicial si el motor la registra. `client` puede ser cero si la persona se desconectó antes del despacho. |
| `CallVoteCore_OnEnded_Post(voteId, outcome, yes, no, eligible)` | Un cierre por voto iniciado. Devuelve el resultado y la última lectura fiable del conteo. |

El primer veto termina la evaluación y su plugin puede asociar un mensaje
propio al `requestId`. Si un callback de política falla, el Core registra
qué plugin falló y cierra la solicitud como `BlockedByPlugin`.
Los callbacks `_Post` pueden consultar el contexto con la decisión ya tomada.

Natives de consulta

- `CallVoteCore_GetRequest(requestId, request)` escribe en `CallVoteCoreRequest` el
  iniciador, el objetivo, sus AccountID, el tipo, el argumento y el motivo
  de rechazo del motor (`-1` si se desconoce).
- `CallVoteCore_GetVote(voteId, vote)` escribe en `CallVoteCoreInfo` el ID de la
  solicitud, el iniciador, el objetivo, sus AccountID, el tipo, el argumento
  y el equipo. El contexto privado y los conteos se mantienen separados.
- `CallVoteCore_GetTally` devuelve los conteos de la notificación o la última lectura disponible.
- `CallVoteCore_FindNextActiveVote` enumera los votos activos por ID para un
  consumidor cargado tarde. Devuelve cero al terminar.

El contexto de la solicitud se puede consultar desde `_Pre` hasta su
`_Post`, inclusive. El del voto se puede consultar desde el primer forward
que entrega su ID hasta el retorno de `OnEnded_Post`. Los consumidores
copian durante esos callbacks los datos que necesitan para trabajo diferido.
`GetRequest` y `GetVote` devuelven `false` si el ID caducó, la cantidad de
argumentos difiere o el tamaño en celdas es incompatible. En estos casos
conservan la salida del llamador.

## Orden y límites del Core

Cuando el motor crea una votación al procesar una solicitud, el Core
conserva el orden `Request_Post(Accepted) → Started_Post → Ballot_Post →
Ended_Post`. Si la primera papeleta se registra dentro de la llamada de
inicio, captura sus datos en ese momento y los despacha después de
`Started_Post`. Las copias para despacho sirven para ordenar callbacks y
se liberan al entregarlos.
La [traza en SRCDS con un cliente sintético](../diagnostics/native-vote-probe.md#compatibilidad)
confirmó ese anidamiento y mostró el resultado en el tick siguiente.

El conteo se captura tras una operación confirmada del controlador o antes
de que éste descarte el estado final. Un conteo desconocido vale `-1`.
El cierre distingue `Passed`, `Failed`, `Cancelled`, `Interrupted` y
`Unknown`. Un cambio de mapa que interrumpe el voto produce
`Interrupted`. `Passed` expresa el resultado del escrutinio. La ejecución
de un kick o cambio de mapa pertenece al flujo del juego.

El Core observa `TryCreateVote` para resolver la solicitud y `TryCastVote`
para confirmar la papeleta. Durante `VoteControllerThink`, asocia `VotePass` y
`VoteFail` al controlador que los emitió. También observa la cancelación y el
reinicio del controlador para cerrar el contexto pendiente.

## Puesta en marcha y validación

1. **Instrumentar en Linux x86.** Verificar el binario de SRCDS y observar el
   orden de las llamadas con un prototipo de diagnóstico. Comparar la traza
   con los eventos y usermessages del juego. Registrar el módulo, la ABI y
   las claves que se hayan verificado para ese build.
2. **Validar la API.** Implementar el estado del Core y el veto una vez
   comprobado que el punto previo precede al primer cambio de estado.
   Probar inicio, voto inicial, aprobación, derrota, veto y rechazo del
   motor. Incluir dos solicitudes próximas, una desconexión con reutilización
   del slot, un cambio de mapa y una carga tardía de un consumidor. Añadir
   AccountID sintéticos a ambos lados de `2147483647`. Confirmar que todas
   las solicitudes de jugadores cubiertas por la política pasan por el veto
   antes de sustituir el Core.
3. **Verificar la carga y la retirada.** Resolver todos los enlaces
   obligatorios antes de registrar la biblioteca. Si falla uno, revertir
   la instalación parcial y comunicar en consola la clave, el módulo y
   el build. Comprobar que la descarga retire los hooks antes de liberar
   los recursos que usan sus callbacks.
4. **Coordinar el corte.** Migrar primero Manager y el consumidor de
   BanSystem. Preparar por Make un paquete de la misma revisión con la
   Core en SMX, su include, gamedata y los satélites que se distribuyan.
   Validar carga y votaciones en Coop y Versus antes de ampliar la cobertura
   de modos o plataformas. Preparar la vuelta al paquete anterior como una
   sustitución completa de la versión.

Las referencias públicas describen las señales visibles del juego y la API
de DHooks. La ubicación y firma de cada hook se verifican para el build
objetivo. [Protocolo de votación de L4D2](https://wiki.alliedmods.net/Left_4_Voting_2)
· [API de DHooks](https://sm.alliedmods.net/new-api/dhooks/DynamicDetour)
