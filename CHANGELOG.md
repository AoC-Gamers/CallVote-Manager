# Changelog

## Unreleased

### Añadido

- El código propio de lechuga se ofrece bajo GPL-3.0-only. El ZIP incluye el texto de la licencia y los avisos de terceros.

### Cambiado

- `l4d2_votes.smx` reemplaza el Core anterior con una API que distingue la
  solicitud del voto confirmado. Actualiza los consumidores junto con el
  proveedor y su gamedata.

### Desarrollo

- El ZIP instalable se valida mediante Make y excluye los diagnósticos y los manifiestos del build.
