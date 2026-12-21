# Sonda del controlador de votaciones

La primera fase del [diseño del nuevo Core](../voting/core-api-design.md)
usa DHooks para observar las llamadas del servidor y contrastarlas con los
eventos y usermessages del mismo tick. La sonda se compila por separado en
`.build/vote-probe/` con `make build-vote-probe`. Su salida contiene
`plugins/callvote_core_probe.smx` y `gamedata/callvote_core_probe.games.txt`.

La sonda usa callbacks de observación y queda fuera del ZIP de producto.
Registra secuencia, tick, fase, referencia del controlador, slot y valores
numéricos. El código de retorno se registra tal como lo entrega el motor.

## Compatibilidad

`make build-vote-probe` copia el gamedata del Core con el nombre de la sonda.
Ambos usan los mismos seis símbolos de `CVoteController`, validan las
direcciones y las propiedades de red y preparan los mismos tipos de llamada.
La sonda añade una observación tras `ResetData` y registra los ciclos de
`VoteControllerThink` que empiezan con una votación activa.

| Clave de gamedata | Punto observado | Datos de la traza |
|---|---|---|
| `CallVoteCore_TryCreateVote` | Solicitud, entrada y retorno | Iniciador, retorno booleano y estado del controlador. |
| `CallVoteCore_TryCastVote` | Papeleta, entrada y retorno | Slot, retorno entero y conteos antes y después. |
| `CallVoteCore_SendVoteFailedMessage` | Rechazo comunicado por el motor | Cliente y motivo numérico. |
| `CallVoteCore_CancelCurrentVote` | Cancelación, entrada | Estado del controlador cuando el juego inicia la cancelación. |
| `CallVoteCore_ResetData` | Limpieza, entrada y retorno | Conteo e índice activo a ambos lados del reset. |
| `CallVoteCore_VoteControllerThink` | Evaluación, entrada y retorno | Estado del voto antes y después de la evaluación. |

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
cargar `callvote_core_probe`. La consola debe mostrar `hooks=6`. Hacer un voto aceptado, emitir F1/F2 y esperar el resultado.
Repetir con una solicitud que el motor rechace y con un cambio de capítulo.

- Ordenar por `seq` para ver la papeleta inicial dentro de la solicitud.
- Comparar el retorno de `ballot.post` con las variaciones de los conteos y
  los eventos de voto. La sonda conserva el código crudo para esa comparación.
- Comparar el último resultado visible con `reset.pre` y `reset.post`.
  Registrar aparte el cierre al cambiar de mapa.
- Descargar la sonda y repetir un voto normal para comprobar la retirada.

### Prueba de compatibilidad en Linux x86

En SRCDS aislado, el Core y la sonda se cargaron juntos. Un cliente sintético
probó el veto de una solicitud, la aceptación de la siguiente, el descarte de
una papeleta duplicada y el cierre aprobado por 1–0. La misma secuencia pasó
con una copia de la biblioteca cuyo CRC cambió de `9960A100` a `D29B8F2C`
al añadir un byte al final. Es el mismo build en ambos ensayos.

En siete arranques separados se dejó cada símbolo sin resolver por turno y
se asignó a `ResetData` el símbolo de `CancelCurrentVote`. El Core rechazó
cada configuración antes de instalar detours. En copias de prueba del Core
se simuló el fallo de cada una de las nueve activaciones. Se comprobó la
retirada en orden inverso de las fases anteriores y se repitió la votación
con el Core normal en el mismo proceso.

Queda pendiente la comprobación con jugadores humanos, votos fallidos,
cancelaciones y rechazos comunicados por el motor.

[Detours de SourceMod](https://sm.alliedmods.net/new-api/dhooks/DynamicDetour) ·
[Señales de voto de L4D2](https://wiki.alliedmods.net/Left_4_Voting_2)
