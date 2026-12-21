# API de votaciones de L4D2

`callvote/callvote_core.smx` usa DHooks para consultar el controlador de
votaciones del juego. La API pública está en
[`callvote_core.inc`](../../addons/sourcemod/scripting/include/callvote_core.inc).

| Forward | Uso |
| --- | --- |
| `CallVoteCore_OnRequest_Pre` | Consulta `GetRequest` y devuelve `Plugin_Handled` o `Plugin_Stop` para vetar la solicitud. |
| `CallVoteCore_OnRequest_Post` | Informa la decisión en la solicitud. Solo `Accepted` tiene un `voteId`. |
| `CallVoteCore_OnStarted_Post` | Consulta `GetVote` para registrar el inicio confirmado. Un voto originado en el juego puede tener `requestId = 0`. |
| `CallVoteCore_OnBallot_Post` | Registra una papeleta que aceptó el motor. Incluye el primer voto del iniciador cuando el controlador lo registra. |
| `CallVoteCore_OnEnded_Post` | Cierra el voto iniciado con el resultado y el conteo observado. Los conteos desconocidos valen `-1`. |

Usa `requestId` para aplicar políticas y asociar feedback a un intento. Usa
`voteId` para agrupar papeletas y resultados. Ambos son IDs de ejecución.
Copia el contexto que necesites persistir mientras el callback tiene acceso
a él. El primer plugin que veta decide el rechazo y puede recuperar su
propio contexto al recibir `OnRequest_Post(BlockedByPlugin)`.

El Core conserva los callbacks de políticas en orden de carga. SourceMod mantiene
el recuento de consumidores del forward. Al cambiar ese recuento, descargarse un
plugin o reanudarse el Core, se reconstruye la lista en la siguiente solicitud.
El Core omite los consumidores pausados y detiene la evaluación ante el primer
veto o error. El registro de consumidores sigue siendo automático.

`CallVoteCore_GetTally` devuelve el conteo capturado en la notificación
correspondiente o el último observado. `CallVoteCore_FindNextActiveVote` enumera
votos activos. Los clientes desconectados pueden resolverse con índice cero.

## Consultas de contexto en Core 2.0

Declara el `enum struct` correspondiente y consulta sus campos solo si la llamada
devuelve `true`. El compilador pasa el tamaño en celdas como tercer argumento.

```sourcepawn
public Action CallVoteCore_OnRequest_Pre(int requestId)
{
    CallVoteCoreRequest request;
    if (CallVoteCore_GetRequest(requestId, request))
        PrintToServer("Solicitud %d de %d", requestId, request.caller);
    return Plugin_Continue;
}

public void CallVoteCore_OnStarted_Post(int voteId, int requestId)
{
    CallVoteCoreInfo vote;
    if (CallVoteCore_GetVote(voteId, vote))
        PrintToServer("Voto %d del equipo %d", voteId, vote.team);
}
```

El Core comprueba la cantidad de argumentos y el tamaño antes de copiar.
Si la firma es antigua, el tamaño difiere o el ID caducó, devuelve `false`
y deja la salida intacta. La comprobación de tamaño no detecta campos
reordenados. Mantén el orden del include y actualiza todos los consumidores
junto con el Core. Las versiones anteriores del Core carecen de esta comprobación.

## Contrato de identidad

El Core captura el userid y el AccountID del iniciador, el objetivo y cada
votante. El índice de cliente se resuelve al consultar el contexto y puede
valer cero después de una desconexión. El AccountID persiste en la
notificación y conserva sus 32 bits. Cero indica una identidad ausente.

## Instalación coordinada

La biblioteca `callvote_core` sustituye a `l4d2_votes`. No hay alias de la API retirada.
Actualiza el proveedor y todos los consumidores juntos, incluidos los opcionales.

| Referencia anterior | Referencia actual |
| --- | --- |
| `L4D2VOTES_LIBRARY` | `CALLVOTE_CORE_LIBRARY` |
| `L4D2VOTES_ARGUMENT_LENGTH` | `CALLVOTE_CORE_ARGUMENT_LENGTH` |
| `L4D2Votes_*` | `CallVoteCore_*` |
| `L4D2VoteRequest` y `L4D2VoteInfo` | `CallVoteCoreRequest` y `CallVoteCoreInfo` |
| `L4D2VoteRequestResult`, `L4D2VoteChoice` y `L4D2VoteResult` | `CallVoteCoreRequestResult`, `CallVoteCoreChoice` y `CallVoteCoreResult` |
| `sm_l4d2_votes_enable` | `sm_callvote_core_enable` |
| `l4d2_votes.games.txt` | `callvote_core.games.txt` |

Migra las referencias en los CFG y recompila con el include actualizado. Instala el
gamedata nuevo junto con el binario. Las seis claves de las firmas también cambiaron
de prefijo, por lo que renombrar el archivo anterior no basta.

- Distribuye `callvote_core.smx`, `addons/sourcemod/gamedata/callvote_core.games.txt`
  y los consumidores compilados contra el include nuevo.
- Retira `l4d2_votes.smx` si está instalado y carga `callvote_core.smx` antes de Manager
  y BanSystem CallVotes. `sm_callvote_core_enable` viene activada de fábrica.
- El Core requiere L4D2 dedicado, DHooks y las seis firmas de
  `CVoteController` en el mismo gamedata para Linux y Windows x86.
  Las seis firmas de Windows se comprobaron por coincidencia única en
  `server.dll` 2.2.4.3 (SHA-256 `6c543884961f87b8a86cebfc980eabc8501b63387397f1ee583d9e32cecc9950`).
  La carga y las votaciones en SRCDS Windows siguen pendientes.
  Actualiza juntos el SMX y el gamedata para retirar el filtro de CRC anterior.
- Al cargar, el Core rechaza firmas ausentes o direcciones repetidas antes de
  registrar la biblioteca. Después comprueba los mensajes, las propiedades del
  controlador y la activación de los hooks. Si falla una activación, retira
  las anteriores y registra la función y la fase afectadas.

El [diseño del Core](core-api-design.md) detalla el ciclo de vida y la
[sonda del controlador](../diagnostics/native-vote-probe.md) documenta las
observaciones usadas para elegir los hooks.
