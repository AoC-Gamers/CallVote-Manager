# Core de votaciones L4D2 en SourcePawn

Implementación en SourcePawn sobre DHooks para L4D2 dedicado Linux x86
con perfil `l4d2-26770943-linux-x86`. La [sonda del controlador](../diagnostics/native-vote-probe.md)
registró el flujo base. Una prueba del proveedor con un cliente sintético en
SRCDS confirmó veto previo, inicio tras la aceptación, una sola papeleta
inicial ante un intento duplicado y cierre aprobado con conteo `1–0`.
El arranque en frío cargó Manager, Bans, Kick Limit, SQL y BanSystem
CallVotes. Con un CRC alterado para la prueba, el Core rechazó el perfil
antes de registrar la biblioteca y los consumidores obligatorios quedaron
sin cargar.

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
recompilados. El mismo corte de instalación sustituirá `callvote_core.smx`
por el nuevo `l4d2_votes.smx`. Los nombres públicos son `l4d2_votes`
para la biblioteca y `l4d2_votes.inc` para su include público.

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
| `L4D2Votes_OnRequest_Pre(requestId)` | Único punto de decisión síncrono, antes de que la solicitud cambie el estado del juego. `Plugin_Continue` permite que el motor la evalúe. `Plugin_Handled` o `Plugin_Stop` la vetan. |
| `L4D2Votes_OnRequest_Post(requestId, outcome, voteId)` | Un resultado por solicitud. Estados `Accepted`, `RejectedByGame`, `BlockedByPlugin` y `Unconfirmed`. Solo `Accepted` tiene `voteId`. El rechazo del motor requiere una señal verificada. |
| `L4D2Votes_OnStarted_Post(voteId, requestId)` | El controlador confirmó el inicio. Se emite una vez, incluso para un voto que nace en el juego. |
| `L4D2Votes_OnBallot_Post(voteId, client, accountId, choice)` | El controlador registró una papeleta. Incluye la inicial si el motor la registra. `client` puede ser cero si la persona se desconectó antes del despacho. |
| `L4D2Votes_OnEnded_Post(voteId, outcome, yes, no, eligible)` | Un cierre por voto iniciado. Devuelve el resultado y la última lectura fiable del conteo. |

El primer veto termina la evaluación y su plugin puede asociar un mensaje
propio al `requestId`. Si un callback de política falla, el Core registra
qué plugin falló y cierra la solicitud como `BlockedByPlugin`.
Los callbacks `_Post` pueden consultar el contexto con la decisión ya tomada.

Natives de consulta

- `L4D2Votes_GetRequest` devuelve el tipo, argumento, iniciador y objetivo
  capturados. Durante el resultado también expone un motivo del motor si se
  pudo verificar.
- `L4D2Votes_GetVote` devuelve el contexto del voto, el tipo, su alcance,
  los participantes y el controlador lógico por equipo.
- `L4D2Votes_GetTally` devuelve los conteos de la notificación o la última lectura disponible.
- `L4D2Votes_FindNextActiveVote` enumera los votos activos por ID para un
  consumidor cargado tarde. Devuelve cero al terminar.

El contexto de la solicitud se puede consultar desde `_Pre` hasta su
`_Post`, inclusive. El del voto se puede consultar desde el primer forward
que entrega su ID hasta el retorno de `OnEnded_Post`. Los consumidores
copian durante esos callbacks los datos que necesitan para trabajo diferido.
`GetRequest` y `GetVote` devuelven `false` si el ID ya caducó y conservan
las salidas del llamador.

## Orden y límites del Core

Cuando el motor crea una votación al procesar una solicitud, el Core
conserva el orden `Request_Post(Accepted) → Started_Post → Ballot_Post →
Ended_Post`. Si la primera papeleta se registra dentro de la llamada de
inicio, captura sus datos en ese momento y los despacha después de
`Started_Post`. Las copias para despacho sirven para ordenar callbacks y
se liberan al entregarlos.
La [traza en SRCDS con un cliente sintético](../diagnostics/native-vote-probe.md#perfil-de-diagnóstico)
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
