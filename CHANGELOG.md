# Changelog

## Unreleased

### Añadido

- El código propio de lechuga se ofrece bajo GPL-3.0-only. El ZIP incluye el texto de la licencia y los avisos de terceros.

### Cambiado

- Call Vote Core y la sonda validan seis firmas, las propiedades de
  `CVoteController` y los hooks de DHooks sin fijar el CRC del servidor.
  Actualiza el Core junto con `l4d2_votes.games.txt`.

- Call Vote Core vuelve a distribuirse como `callvote/callvote_core.smx` con
  `lechuga` como autor. Retira `l4d2_votes.smx` si instalaste esa versión.
- El include público vuelve a llamarse `callvote_core.inc`. Para recompilar
  los consumidores, usa `#include <callvote_core>`.
- La API `l4d2_votes` distingue la solicitud del voto confirmado. Actualiza
  los consumidores junto con el proveedor y su gamedata.

### Desarrollo

- El ZIP instalable se valida mediante Make y excluye los diagnósticos y los manifiestos del build.
