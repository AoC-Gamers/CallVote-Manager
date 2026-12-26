# Compilación y distribución

GNU Make y Python 3.10 o posterior ejecutan las mismas fases en local y en
[GitHub Actions](../../.github/workflows/sourcemod-build.yml).

```sh
make deps-smx
make build-smx
make package-smx
make release
make validate-artifact
```

- `deps-smx` descarga `spcomp` y sus includes en `.deps/smx/`. `SOURCEMOD_VERSION` selecciona la rama publicada de SourceMod. El valor predeterminado es `1.12` y el build concreto depende del SDK descargado.
  `SPCOMP` permite seleccionar un compilador ya instalado.
- `build-smx` deja los binarios y recursos en `.build/smx/` y el diagnóstico en
  `.build/build-smx-compile.log`.
- `package-smx` prepara y valida el árbol en `.build/package-smx/`.
- `release` prepara `dist/sourcemod/artifact/`, lo valida y genera el ZIP local
  en `dist/release/`. `RELEASE_BASENAME` permite cambiar el nombre.
- `validate-artifact` compara el árbol final con el mapa y las fuentes actuales.
  `SOURCEMOD_ARTIFACT_DIR` permite seleccionar otro árbol.
- `clean` limpia `.build/` y `dist/`. `clean-all` también limpia `.deps/`.

Desde otro directorio se puede usar `make -f "/ruta/al repositorio/Makefile" <target>`.
Las rutas relativas de las opciones de build y paquete se resuelven desde el
repositorio. Las variables se pueden pasar a Make o heredar del entorno.

## Contenido

El [mapa de paquete](../../scripts/package/package-map.json) declara los
entrypoints, sus destinos y los archivos que acompañan a cada plugin.

- `callvote_bans.sp` → `addons/sourcemod/plugins/callvote/callvote_bans.smx`
- `callvote_core.sp` → `addons/sourcemod/plugins/callvote/callvote_core.smx`
- `callvote_kicklimit.sp` → `addons/sourcemod/plugins/callvote/callvote_kicklimit.smx`
- `callvote_manager.sp` → `addons/sourcemod/plugins/callvote/callvote_manager.smx`
- `callvote_log.sp` → `addons/sourcemod/plugins/callvote/callvote_log.smx`

El módulo `scripting/callvote_bans/adminmenu.sp` se compila dentro de Bans.
El ZIP incluye su fuente y las traducciones del menú en `callvote_bans.phrases.txt`.

Manager resuelve las etiquetas de voto en `scripting/callvote_manager/printlocalized.sp` y Bans en `scripting/callvote_bans/notification.sp`. El ZIP incluye ambos archivos y conserva las traducciones de `callvote_common.phrases.txt`.

El ZIP conserva `plugins/callvote/` y su SQL de inicialización. El harness `callvote_testing.sp` se usa para pruebas manuales.
El ZIP incluye las fuentes SourcePawn de producto, los recursos seleccionados, el
`README.md`, `LICENSE` y `NOTICES.md`. El mapa, las guías técnicas
y el log de compilación se consultan en el repositorio o en el resultado del build.

## Dependencias

El build utiliza los includes de SourceMod y los que están versionados en
`addons/sourcemod/scripting/include/`. Consulta [Requisitos e integraciones de CallVote Core](../voting/README.md)
para los proveedores del juego y los requisitos de ejecución.

### Bibliotecas incluidas en el repositorio

Core y sus interfaces públicas se compilan con el SDK de SourceMod. Para
recompilar los demás plugins usa el árbol `scripting/include/` del repositorio.
Los plugins externos que antes obtenían SteamIDTools a través de
`callvote_stock.inc` deben incluir el adaptador que usen.

| Biblioteca y revisión | Uso |
| --- | --- |
| [SteamIDTools 4.0.0](https://github.com/AoC-Gamers/SteamIDTools/tree/c762049829386c941111ee1310c4f50f51273929) | Call Vote Log convierte identidades. KickLimit y Bans usan el adaptador de clientes. Solo Bans usa el de comandos. |
| [Colors](https://github.com/AoC-Gamers/L4D2-Competitive-Refined/blob/516fc85094ab74313bfe91807b12c1c6abb23100/libraries/colors/include/colors.inc) | Mensajes y respuestas de Manager, Bans, Call Vote Log y KickLimit. |
| [L4D2 Translation Localizer](https://github.com/AoC-Gamers/L4D2-Translation-Localizer/tree/5516cd3bc7c89d43fa54df6474b14f1f58fd0774) | Language Manager 1.0.0 para Bans y Manager. Campaign Manager 2.0.0 para Manager. |
| [SM-Localizer 0.96](https://github.com/dragokas/SM-Localizer/tree/c989271c9b7275b103ac12427d23fe760893e5b7) | Bans y Manager consultan las traducciones de Valve. Localizer normaliza las claves del `StringMap` de SourceMod para ignorar diferencias de mayúsculas. La carga inicial omite los subtítulos `closecaption_*`. Se mantienen las protecciones locales para cerrar SQLite con operaciones pendientes. |
| [Left 4 DHooks 1.175](https://github.com/SilvDev/Left4DHooks/tree/7672bdefc4e03a693ae7fdc06e470df41b4cc069) | Manager consulta equipos y modo de juego. CommCore incluye los tipos de equipo al compilar Bans. |
| [BuiltinVotes](https://github.com/L4D-Community/builtinvotes/tree/eaa2a578ad82c1d2e14041229dc6479470750adb) | Manager necesita el include para compilar. La extensión es opcional al ejecutar el plugin. |
| [CommCore 0.3.0](https://github.com/AoC-Gamers/L4D2-CommSuite/tree/26a91f21ee3900a209ce100aa133e29eb372280a) | Integración opcional para capturar motivos en el panel de Bans antes de que se muestre el chat. |

## Pruebas

`make test-ci` comprueba la correspondencia entre símbolos, funciones y fases
de los hooks, los esquemas de instalación y el publicador con un cliente GitHub simulado.
`make build-vote-probe` compila la [sonda de SRCDS](../diagnostics/native-vote-probe.md)
fuera del ZIP.

`make test-offline` ejecuta en JIT e intérprete las pruebas de identidad, veto, restricciones, límites de kick, captura del motivo administrativo, claves de Localizer y disponibilidad de BuiltinVotes.
`STEAMIDTOOLS_ROOT` debe apuntar al entorno preparado con el SDK en
`deps/sourcemod-linux` y la VM con nativos de cadenas de SteamIDTools en
`deps/sourcepawn/objdir`. La VM estándar carece de esos nativos.

## Prueba del contexto en SRCDS

`make build-vote-context-test` compila `.build/diagnostics/callvote_context_test.smx`
fuera del ZIP. Usa un SRCDS cooperativo aislado, vacío y en dificultad normal.
Carga solo el Core y su gamedata, con `sv_hibernate_when_empty 0`, `sv_cheats 1`
y `sb_all_bot_game 1`. Carga manualmente el plugin de prueba tras iniciar el mapa.

La prueba crea un cliente simulado, veta su primera solicitud y aprueba el
cambio de dificultad a Hard en la segunda. Comprueba los tamaños incorrectos,
el vínculo entre ambos IDs y la caducidad de los contextos. Busca
`CALLVOTE_CONTEXT_PASS` en consola y descarta la instancia de prueba.

## CI

GitHub Actions usa la variable de organización `SOURCEMOD_VERSION` para
seleccionar la rama del SDK. La preparación falla si la variable falta o tiene
un formato distinto de `mayor.menor`.

GitHub Actions prepara el host, ejecuta las fases de Make y guarda el ZIP como artefacto. El job `publish-channel` toma ese ZIP y publica desde `main` o `develop` con permisos de escritura. Las pull requests generan artefactos temporales.

El [workflow de releases versionadas](../../.github/workflows/release.yml) conserva el prefijo de tags y los nombres de ZIP del proyecto.

## Caché local de SourceMod en Linux

`make deps-smx` comparte los paquetes por SHA-256 en
`${XDG_CACHE_HOME:-$HOME/.cache}/sourcemod`.
Cada preparación consulta el origen de la rama móvil. Si el servidor confirma el ETag y el SHA-256 local coincide, se reutiliza la descarga. Cada proyecto recibe una copia privada de los compiladores y los includes en la ruta habitual.

Para cambiar de ubicación, define `SMX_CACHE_DIR` con una ruta absoluta
externa al proyecto. Usa `make deps-smx SMX_CACHE_DIR=off` para seguir
el flujo anterior. La caché local no participa en CI.
