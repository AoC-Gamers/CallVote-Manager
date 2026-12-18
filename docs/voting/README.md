# API de votaciones de L4D2

`callvote/callvote_core.smx` usa DHooks para consultar el controlador de
votaciones del juego. La API pública está en
[`callvote_core.inc`](../../addons/sourcemod/scripting/include/callvote_core.inc).

| Forward | Uso |
| --- | --- |
| `L4D2Votes_OnRequest_Pre` | Consulta `GetRequest` y devuelve `Plugin_Handled` o `Plugin_Stop` para vetar la solicitud. |
| `L4D2Votes_OnRequest_Post` | Informa la decisión en la solicitud. Solo `Accepted` tiene un `voteId`. |
| `L4D2Votes_OnStarted_Post` | Consulta `GetVote` para registrar el inicio confirmado. Un voto originado en el juego puede tener `requestId = 0`. |
| `L4D2Votes_OnBallot_Post` | Registra una papeleta que aceptó el motor. Incluye el primer voto del iniciador cuando el controlador lo registra. |
| `L4D2Votes_OnEnded_Post` | Cierra el voto iniciado con el resultado y el conteo observado. Los conteos desconocidos valen `-1`. |

Usa `requestId` para aplicar políticas y asociar feedback a un intento. Usa
`voteId` para agrupar papeletas y resultados. Ambos son IDs de ejecución.
Copia el contexto que necesites persistir mientras el callback tiene acceso
a él. El primer plugin que veta decide el rechazo y puede recuperar su
propio contexto al recibir `OnRequest_Post(BlockedByPlugin)`.

`L4D2Votes_GetTally` devuelve el conteo capturado en la notificación
correspondiente o el último observado. `L4D2Votes_FindNextActiveVote` enumera
votos activos. Los clientes desconectados pueden resolverse con índice cero.

## Contrato de identidad

El Core captura el userid y el AccountID del iniciador, el objetivo y cada
votante. El índice de cliente se resuelve al consultar el contexto y puede
valer cero después de una desconexión. El AccountID persiste en la
notificación y conserva sus 32 bits. Cero indica una identidad ausente.

## Instalación coordinada

- Distribuye `callvote_core.smx`, `addons/sourcemod/gamedata/l4d2_votes.games.txt`
  y los consumidores compilados contra el include nuevo.
- Retira `l4d2_votes.smx` si está instalado y carga `callvote_core.smx` antes de Manager
  y BanSystem CallVotes. `sm_l4d2_votes_enable` viene activada de fábrica.
- El Core requiere L4D2 dedicado, DHooks y las seis firmas de
  `CVoteController` en el gamedata de Linux. La plataforma probada es Linux x86.
  Actualiza juntos el SMX y el gamedata para retirar el filtro de CRC anterior.
- Al cargar, el Core rechaza firmas ausentes o direcciones repetidas antes de
  registrar la biblioteca. Después comprueba los mensajes, las propiedades del
  controlador y la activación de los hooks. Si falla una activación, retira
  las anteriores y registra la función y la fase afectadas.

El [diseño del Core](core-api-design.md) detalla el ciclo de vida y la
[sonda del controlador](../diagnostics/native-vote-probe.md) documenta las
observaciones usadas para elegir los hooks.
