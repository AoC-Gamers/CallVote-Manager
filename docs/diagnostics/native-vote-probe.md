# Sonda del controlador de votaciones

La primera fase del [diseño del nuevo Core](../voting/core-api-design.md)
usa DHooks para observar las llamadas del servidor y contrastarlas con los
eventos y usermessages del mismo tick. La sonda se compila por separado en
`.build/vote-probe/` con `make build-vote-probe`. Su salida contiene
`plugins/l4d2_votes_probe.smx` y `gamedata/l4d2_votes_probe.games.txt`.

La sonda usa callbacks de observación y queda fuera del ZIP de producto.
Registra secuencia, tick, fase, referencia del controlador, slot y valores
numéricos. El código de retorno se registra tal como lo entrega el motor.

## Perfil de diagnóstico

El perfil `l4d2-26770943-linux-x86` corresponde al dedicado L4D2 `2.2.4.3`
del build público `26770943`. El catálogo de L4D2node identifica los cinco
símbolos de `CVoteController`. El manifiesto de Steam y la inspección del
`server_srv.so` de ese build fijan el CRC `9960A100`. El gamedata resuelve
por nombre de símbolo, por lo que las direcciones del catálogo sirven como
referencia al leer su descompilación. [CVoteController en L4D2node](https://binaries.l4d2node.org/b/server_srv.so/c/CVoteController)
· [Depot Linux del servidor dedicado](https://steamdb.info/depot/222863/manifests/)

Si el CRC de la biblioteca de juego cargada difiere, SourceMod deja el
perfil fuera de la configuración y la sonda termina la carga antes de
instalar detours. Si falla la activación de uno de los callbacks, la sonda
retira los que ya había instalado.

| Clave de gamedata | Punto observado | Datos de la traza |
|---|---|---|
| `VoteProbe_TryCreateVote` | Solicitud, entrada y retorno | Iniciador, retorno booleano y estado del controlador. |
| `VoteProbe_TryCastVote` | Papeleta, entrada y retorno | Slot, retorno entero y conteos antes y después. |
| `VoteProbe_SendVoteFailedMessage` | Rechazo comunicado por el motor | Cliente y motivo numérico. |
| `VoteProbe_CancelCurrentVote` | Cancelación, entrada | Estado del controlador cuando el juego inicia la cancelación. |
| `VoteProbe_ResetData` | Limpieza, entrada y retorno | Conteo e índice activo a ambos lados del reset. |

En una votación de Coop con un cliente sintético, SRCDS emitió
`VoteStart` y registró el primer sí dentro de `TryCreateVote`. La traza
ordenó `request.pre`, `VoteStart`, `ballot.pre`, `vote_cast_yes`,
`ballot.post` con código `0` y `request.post` con retorno `1` en el
mismo tick. El intento de votar dos veces devolvió código `4` y dejó
el conteo en un sí. `VotePass` llegó en el tick siguiente.

En el cambio de capítulo se observó un reset del controlador del mapa
nuevo. El reset es una transición de estado y por sí solo deja
indeterminado el resultado del voto anterior.

## Comprobación en SRCDS

En el servidor de prueba, copiar la salida a la raíz activa de SourceMod y
cargar `l4d2_votes_probe`. La consola debe identificar el perfil y el número
de hooks activos. Hacer un voto aceptado, emitir F1/F2 y esperar el resultado.
Repetir con una solicitud que el motor rechace y con un cambio de capítulo.

- Ordenar por `seq` para ver la papeleta inicial dentro de la solicitud.
- Comparar el retorno de `ballot.post` con las variaciones de los conteos y
  los eventos de voto. La sonda conserva el código crudo para esa comparación.
- Comparar el último resultado visible con `reset.pre` y `reset.post`.
  Registrar aparte el cierre al cambiar de mapa.
- Descargar la sonda y repetir un voto normal para comprobar la retirada.

La carga, descarga y recarga pasaron en SRCDS Linux x86 con SourceMod
`1.12.0.7260`. Un CRC alterado fue rechazado antes de habilitar los hooks.
Queda pendiente la comprobación con jugadores humanos, votos fallidos,
cancelaciones y rechazos comunicados por el motor.
[Detours de SourceMod](https://sm.alliedmods.net/new-api/dhooks/DynamicDetour) ·
[Señales de voto de L4D2](https://wiki.alliedmods.net/Left_4_Voting_2)
