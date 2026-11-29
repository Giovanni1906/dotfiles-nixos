# Registro de Decisiones Arquitectónicas (ADRs)

*Decisiones reconstruidas a partir del código actual y del historial de Git (27 commits, 2026-06-22 → 2026-10-04). Las fechas son las del commit que introdujo el cambio. Las decisiones nuevas se añaden al final con el siguiente número.*

## ADR-001: NixOS declarativo para el sistema, symlinks para el usuario
- **Fecha**: 2026-06-22
- **Contexto**: Se necesita reproducir el mismo escritorio en varias PCs sin reconfigurar a mano.
- **Decisión**: Paquetes y servicios en `configuration.nix`; configuración de aplicaciones en `config/` enlazada a `~/.config` mediante `init.sh` (`ln -sfn`). No se usa Home Manager ni GNU Stow.
- **Consecuencias**:
  - Positivas: editar un archivo del repo aplica el cambio al instante (recargar la app); curva de aprendizaje baja.
  - Negativas: la capa de usuario no es declarativa (no hay rollback); `init.sh` hace `rm -rf` de carpetas existentes; rutas como `/home/nova` quedan hardcodeadas.

## ADR-002: Una carpeta de configuración NixOS por equipo (reemplazada por ADR-019)
- **Fecha**: 2026-06-22 (`nixos/` → `nixos-laptop-hp/`); `nixos-pc-asus/` el 2026-09-03; `nixos-laptop-hp/` eliminado el 2026-09-26.
- **Contexto**: `hardware-configuration.nix` contiene UUIDs de disco; usarlo en otra máquina deja el sistema sin arrancar.
- **Decisión**: Cada equipo tiene su `nixos-<equipo>/`. En el equipo actual, `/etc/nixos/*.nix` son **symlinks** a `nixos-pc-asus/`. El README recomienda **copiar** (no enlazar) en máquinas nuevas.
- **Consecuencias**:
  - Positivas: el repo versiona la configuración real del sistema.
  - Negativas: el contenido de `configuration.nix` se duplica entre equipos (no hay módulo común); la recomendación del README y la práctica actual no coinciden.

## ADR-003: Hyprland + greetd/tuigreet en lugar de KDE Plasma + SDDM (tuigreet reemplazado en ADR-017)
- **Fecha**: 2026-06-22 (Plasma/SDDM quedan comentados en `configuration.nix`)
- **Contexto**: Se busca un escritorio ligero, por teclado y muy personalizable sobre Wayland.
- **Decisión**: `programs.hyprland.enable`, login en TTY con `tuigreet` que ejecuta `start-hyprland`. Las piezas del escritorio se ensamblan a mano (Waybar, Rofi, Mako, swaybg, swaylock, nm-applet).
- **Consecuencias**:
  - Positivas: control total, consumo bajo, atajos coherentes.
  - Negativas: cada función de escritorio (polkit, temas, portapapeles, notificaciones) hay que configurarla explícitamente; cambios de sintaxis entre versiones de Hyprland (p. ej. `windowrule … match:class`) obligan a migrar.

## ADR-004: Cursor Catppuccin servido desde el perfil del sistema (un color por tema en ADR-026)
- **Fecha**: 2026-06-28; ajustes 2026-07-06 y 2026-09-03
- **Contexto**: El cursor aparecía distinto o invisible según la app (GTK, Xwayland, Hyprland).
- **Decisión**: Instalar `catppuccin-cursors.mochaSky` vía Nix y, en paralelo: variables `XCURSOR_*`/`HYPRCURSOR_*` en Nix y Hyprland, symlinks a `/run/current-system/sw/share/icons` en `~/.icons` y `~/.local/share/icons`, `index.theme` heredando el tema, `dconf`/`hyprctl setcursor` al iniciar y `no_hardware_cursors = true` + `inactive_timeout = 0`.
- **Consecuencias**:
  - Positivas: cursor consistente.
  - Negativas: la misma configuración está en 5–6 sitios; difícil saber cuál es la que realmente funciona.

## ADR-005: Tema oscuro unificado Adwaita-dark + paleta azul/Catppuccin (paleta centralizada en ADR-015)
- **Fecha**: 2026-07-06
- **Decisión**: GTK 2/3/4 con `Adwaita-dark` (generados con `nwg-look`), `color-scheme prefer-dark` vía dconf al inicio, Waybar/Rofi/Kitty con acento `#3399cc` y bordes Catppuccin.
- **Consecuencias**: apariencia coherente; las apps Qt no están tematizadas (el bloque `qt` está comentado) y el tema de iconos `breeze-dark` referenciado en GTK no está instalado.

## ADR-006: Aplicaciones fuera de nixpkgs vía Flatpak y AppImage
- **Fecha**: 2026-07-27; Thorium reactivado 2026-09-30
- **Contexto**: Zen Browser y Thorium no están (o no actualizados) en nixpkgs.
- **Decisión**: `services.flatpak.enable` + Flathub para Zen (`$browser = app.zen_browser.zen`); Thorium como AppImage descargado por `init.sh` a `~/.local/bin/appimages/` y ejecutado con `appimage-run`.
- **Consecuencias**: navegadores actuales sin empaquetar; versiones fuera del control de Nix (Thorium fijado a `M128.0.6613.189` AVX2, sin actualización automática).

## ADR-007: Valent en lugar de KDE Connect
- **Fecha**: 2026-07-28 / 2026-07-29
- **Contexto**: Integración celular ↔ PC (notificaciones, portapapeles, comandos remotos) sin depender de KDE.
- **Decisión**: Paquete `valent` arrancado como servicio GApplication; `programs.kdeconnect` comentado; firewall abierto 1714–1764 TCP/UDP; portales XDG Hyprland + GTK. El portapapeles se envía al celular con `wl-paste --watch` → `utils/valent-clipboard.sh` → `gdbus`.
- **Consecuencias**: integración GTK nativa; el ID del dispositivo está hardcodeado; todo lo copiado (incluidas contraseñas) se envía al celular.

## ADR-008: Thunar como gestor de archivos (en lugar de Dolphin)
- **Fecha**: 2026-07-29
- **Decisión**: `programs.thunar` con plugins de archivo y volúmenes, `tumbler` para miniaturas, `gvfs` para montajes; Dolphin y breeze comentados.
- **Consecuencias**: menos dependencias Qt/KDE y mejor encaje con el tema GTK.

## ADR-009: Secretos en `.env` local no versionado
- **Fecha**: 2026-07-29
- **Contexto**: Desbloquear la pantalla remotamente desde Valent requiere la contraseña.
- **Decisión**: `.env` en la raíz (en `.gitignore`, `chmod 600` desde `init.sh`), plantilla en `.env.example`. Comando remoto: `source ~/dotfiles/.env && wtype "$PASS_SWAYLOCK" && wtype -k Return`.
- **Consecuencias**: el secreto no llega a Git, pero se guarda en texto plano y cualquier celular emparejado puede desbloquear la sesión.

## ADR-010: Acceso remoto con Tailscale + WayVNC
- **Fecha**: 2026-07-28 (Tailscale); 2026-10-04 (WayVNC al arranque); 2026-10-16 (espera sin límite); 2026-10-29 (supervisión en bucle + WayVNC desde el login `nwg-hello`)
- **Decisión**: `services.tailscale.enable` y `sudo tailscale up` al final de `init.sh`. WayVNC (cliente AVNC en el celular) solo por Tailscale y sin contraseña: `utils/wayvnc-tailscale.sh` (al iniciar sesión con `exec` en `hyprland.conf` y alias `remote-conexion`) comprueba que la IP ya esté asignada a la interfaz `tailscale0` en el kernel (`ip -4 -o addr show dev tailscale0`), evita duplicados con `flock` y mantiene `wayvnc` en un bucle que reintenta si el puerto aún está ocupado o si `tailscaled` se reinicia. Además, el Hyprland del greeter (`nixos/modulos/tema.nix`) también lanza `wayvnc` en `tailscale0:5900` para poder iniciar sesión en `nwg-hello` desde AVNC apenas enciende la PC, y lo cierra al entrar a la sesión del usuario.
- **Consecuencias**: control remoto desde cualquier lugar con Tailscale activo en el celular, incluso desde antes de iniciar sesión al encender la PC; al pasar del login a la sesión de usuario hay un corte de ~1 s mientras el puerto 5900 pasa del greeter a la sesión. Cualquier dispositivo de la tailnet puede controlar el escritorio (ver `06-errores-conocidos.md`).

## ADR-011: Lógica de escritorio en scripts Bash conectados a Waybar/Rofi
- **Fecha**: 2026-06-24 (powermenu), Pomodoro desde el primer commit
- **Decisión**: Funciones como Pomodoro (25/5/15 min, 4 rondas) y menú de apagado (Rofi dmenu) se escriben como scripts Bash con estado en `/tmp`, en lugar de usar programas externos.
- **Consecuencias**: cero dependencias extra y fácil de modificar; sin tests y sin manejo de errores.

## ADR-012: Mantenimiento automático del store de Nix
- **Fecha**: 2026-07-06
- **Decisión**: `nix.gc` semanal (`--delete-older-than 7d`) y `auto-optimise-store`; alias `nix-clean` para limpieza manual.
- **Consecuencias**: disco controlado; rutas hardcodeadas a `/nix/store/...` (como el tema de Rofi) pueden desaparecer tras una actualización + GC.

## ADR-013: Zoom de Kitty con CTRL + rueda vía Hyprland y control remoto
- **Fecha**: 2026-10-04
- **Contexto**: Se quiere cambiar el tamaño de fuente de Kitty con `CTRL + rueda del ratón`. Kitty no permite asignar la rueda en `mouse_map` (solo botones).
- **Decisión**: Hyprland captura `CTRL + mouse_up/mouse_down` con `bindn` (no consume el evento) y ejecuta `utils/kitty-zoom.sh`, que toma el PID de la ventana enfocada y, si existe el socket `$XDG_RUNTIME_DIR/kitty-<pid>`, llama a `kitty @ set-font-size`. Kitty tiene `allow_remote_control socket-only` y `listen_on unix:${XDG_RUNTIME_DIR}/kitty`.
- **Consecuencias**:
  - Positivas: en otras apps `CTRL + rueda` sigue funcionando igual; el socket solo es accesible por el usuario y no se acepta control por secuencias de escape.
  - Negativas: cualquier proceso del usuario puede controlar Kitty por el socket; como el evento no se consume, Kitty también recibe la rueda (puede desplazar el historial o llegar a programas con ratón como `nvim`); las ventanas de Kitty abiertas antes del cambio no tienen socket hasta reiniciarlas.

## ADR-014: pwvucontrol en lugar de pulsemixer como gestor de volumen
- **Fecha**: 2026-10-04
- **Contexto**: `pulsemixer` (TUI en Kitty, clase `pomo-mixer`) no encajaba con el flujo visual del escritorio.
- **Decisión**: `pwvucontrol` (GTK4, nativo de PipeWire) se abre/cierra con clic en el módulo `pulseaudio` de Waybar; Hyprland lo hace flotante (760×450) debajo de la barra, a la derecha, con opacidad 0.9/0.8.
- **Consecuencias**: interfaz gráfica que sigue el modo oscuro (libadwaita + `prefer-dark`) y gestiona dispositivos y apps por separado; la posición está fijada en píxeles para un monitor de 1920 px de ancho.

## ADR-015: Tema único en `tema/tema.conf` con generador (presets y archivos sin versionar en ADR-020)
- **Fecha**: 2026-10-04
- **Contexto**: Los colores, la fuente y los radios estaban repetidos en Hyprland, Waybar, Kitty, Rofi, `powermenu.sh` y `atajos.sh`, con valores que ya no coincidían (Kitty usaba una fuente no instalada, GTK un tema de iconos inexistente). Cambiar el aspecto obligaba a tocar 6+ archivos.
- **Decisión**: `tema/tema.conf` con líneas `NOMBRE="valor"`, formato válido a la vez para bash (`source`) y TOML (`builtins.fromTOML`). `utils/aplicar-tema.sh` genera un archivo `tema.*` por app en el formato que cada una entiende y recarga lo que está corriendo; las configs lo incluyen y solo conservan el diseño. Rofi pasa a un único tema propio (`themes/nova.rasi`) que usan el lanzador, el menú de apagado y la lista de atajos. Mako se versiona como archivo generado.
- **Consecuencias**:
  - Positivas: cambiar un color o la fuente es editar una línea y ejecutar `tema-aplicar`; GRUB y el login usan los mismos valores.
  - Negativas: los archivos generados se versionan y pueden quedar desfasados si se edita `tema.conf` sin ejecutar el generador; el formato compartido no admite `$` ni comillas simples.

## ADR-016: GRUB con tema propio en lugar de systemd-boot
- **Fecha**: 2026-10-04
- **Contexto**: systemd-boot no admite temas; el arranque mostraba un menú de texto y mensajes del kernel que no encajaban con el escritorio.
- **Decisión**: `boot.loader.grub` EFI (`device = "nodev"`). `tema/tema.nix` construye el tema en Nix: fondo de pantalla desenfocado y teñido con `FONDO`, fuentes `.pf2` generadas desde la fuente del tema, cajas redondeadas e iconos Nerd Font en `ACENTO`, textos en español y entradas extra (firmware UEFI, reiniciar, apagar). Arranque silencioso con `quiet`, `udev.log_level=3` y `initrd.verbose = false`.
- **Consecuencias**:
  - Positivas: el menú de arranque sigue la paleta y se regenera solo con `nix-switch` al cambiar el tema.
  - Negativas: la entrada de systemd-boot queda en la partición EFI como respaldo; el diseño está pensado para 1920×1080 (`gfxmodeEfi`).

## ADR-017: nwg-hello en lugar de tuigreet
- **Fecha**: 2026-10-04
- **Contexto**: `tuigreet` es de texto y no podía seguir los colores ni el fondo del escritorio.
- **Decisión**: greetd ejecuta un Hyprland mínimo (`start-hyprland -- --config` generado en `tema/tema.nix`) que pone el fondo de pantalla con `swaybg` y abre `nwg-hello` con desenfoque (`layerrule … match:namespace nwg-hello`). El CSS, la plantilla (con `message-label` para los errores) y los textos en español (`es_MX`) se generan desde el tema; al cerrar el greeter, `hyprctl dispatch exit` termina su Hyprland.
- **Consecuencias**:
  - Positivas: login gráfico con la misma paleta, fuente, cursor y fondo que la sesión.
  - Negativas: arranca un compositor más antes de la sesión (≈1 s); el paquete `nwg-hello` se sobrescribe (`overrideAttrs`) para añadir el idioma.

## ADR-018: hyprlock + hypridle en lugar de swaylock
- **Fecha**: 2026-10-04
- **Contexto**: El bloqueo al suspender era `swaylock-effects` (un anillo sobre una captura desenfocada) lanzado a mano desde el menú de apagado con `swaylock -f && sleep 1 && systemctl suspend`; no seguía el diseño del login y otras suspensiones (desde el login o `systemctl suspend`) no bloqueaban.
- **Decisión**: `programs.hyprlock` (paquete + PAM) con `config/hypr/hyprlock.conf`, que repite el panel del login (reloj, fecha, avatar, campo de contraseña) sobre el fondo desenfocado y toma colores, fuente y radio de `config/hypr/tema.conf`. `hypridle` (arrancado con `exec-once`) bloquea en `before_sleep_cmd` y enciende la pantalla al volver; no tiene temporizadores de inactividad. El menú de apagado y Valent suspenden con `systemctl suspend` y bloquean con `loginctl lock-session`.
- **Consecuencias**:
  - Positivas: bloqueo y login se ven iguales; cualquier suspensión bloquea antes de dormir, sin `sleep` de espera.
  - Negativas: si `hypridle` no está corriendo, suspender no bloquea; las posiciones del panel están en píxeles para 1920×1080.

## ADR-019: Módulos por función + equipos, con el hardware fuera del repo
- **Fecha**: 2026-10-04
- **Contexto**: Cada máquina nueva se montaba copiando `nixos-pc-asus/` (con su `hardware-configuration.nix`) y editando la copia. Las copias divergían, un cambio común había que repetirlo en cada carpeta, y `/etc/nixos` enlazado al hardware de la ASUS hacía que otras PCs no arrancaran.
- **Decisión**: La configuración de sistema se parte en `nixos/modulos/` (base, escritorio, tema, desarrollo, remoto, juegos). Cada máquina tiene `nixos/equipos/<equipo>/default.nix`, que solo elige módulos y define lo propio (hostname, arranque, `stateVersion`). `/etc/nixos/configuration.nix` es un archivo local que escribe `init.sh` e importa `./hardware-configuration.nix` (el de la máquina, nunca versionado) y el equipo. Los equipos nuevos salen de `nixos/equipos/plantilla` con `./init.sh nuevo-equipo <nombre>`. La opción `dotfiles.equipo` permite que el alias `nix-config` abra el archivo del equipo actual.
- **Consecuencias**:
  - Positivas: un cambio común se escribe una vez y llega a todas las máquinas con `git pull`; quitar Steam de la laptop es comentar `juegos.nix` en su equipo; una configuración ya no puede arrancar con los discos de otra PC.
  - Negativas: `hardware-configuration.nix` no tiene respaldo en git (se regenera con `nixos-generate-config`); las rutas absolutas `/home/nova/dotfiles` obligan a clonar en esa ubicación.

## ADR-020: Temas predefinidos con selector y archivos generados sin versionar
- **Fecha**: 2026-10-04
- **Contexto**: Con un solo `tema/tema.conf` versionado, cambiar de aspecto era editar valores a mano, y cada `tema-aplicar` ensuciaba git con los archivos generados (que además chocaban entre máquinas con temas distintos).
- **Decisión**: Los temas viven en `tema/temas/<nombre>.conf` (con `NOMBRE` y `DESCRIPCION`). `tema/tema.conf` pasa a ser un symlink local al elegido; `nixos/modulos/tema.nix` cae a `nova.conf` si no existe. `utils/elegir-tema.sh` (`SUPER + F2`, sin botón en Waybar) muestra en Rofi una vista previa de cada tema (fondo + franjas de color generadas con ImageMagick y cacheadas) y aplica el elegido con `aplicar-tema.sh <nombre>`. Los archivos generados (`config/*/tema.*`, `config/mako/config`) salen de git.
- **Consecuencias**:
  - Positivas: cambiar de tema es un atajo; cada máquina puede tener el suyo; `git status` queda limpio.
  - Negativas: tras clonar hay que ejecutar `init.sh usuario` (o `tema-aplicar`) antes de que Hyprland, Waybar y Kitty encuentren sus `tema.*`; GRUB y el login no cambian hasta `nix-switch`.

## ADR-021: `init.sh` por pasos, idempotente y con respaldos
- **Fecha**: 2026-10-04
- **Contexto**: El `init.sh` anterior hacía `rm -rf` de las carpetas de `~/.config`, no se detenía ante errores, anidaba carpetas al repetirse (fastfetch, `icons/icons`), escribía rutas con `~` literal en `.bash_profile`, descargaba Thorium en cada ejecución y no tocaba la configuración del sistema.
- **Decisión**: Script con `set -euo pipefail` y subcomandos: `usuario` (enlaces, archivos locales, tema), `sistema [equipo]` (escribe `/etc/nixos/configuration.nix`, migra symlinks antiguos, conserva o regenera el hardware y ejecuta `nixos-rebuild switch`), `apps`, `red`, `actualizar` (`git pull --rebase --autostash` + usuario + sistema), `nuevo-equipo` y `todo` (por defecto). Lo que reemplaza lo respalda; `--simular` muestra los comandos con `sudo` sin ejecutarlos; los avisos se resumen al final.
- **Consecuencias**:
  - Positivas: instalar y actualizar es el mismo script; se puede repetir sin efectos acumulados; el alias `dotfiles-actualizar` sincroniza una máquina en un paso.
  - Negativas: depende de que el repo esté en `~/dotfiles`; `nixos-rebuild switch` en `actualizar` tarda aunque no haya cambios de sistema.

## ADR-022: Tareas en un tablero kanban de Notion
- **Fecha**: 2026-10-04
- **Contexto**: Los cambios grandes (reorganización, arranque, sesión) tienen varios pasos, algunos solo los puede hacer el usuario (sudo, reiniciar), y no quedaba registro de qué estaba hecho y qué faltaba revisar.
- **Decisión**: Cada tarea es una tarjeta en el tablero de Notion "nixos" con diagnóstico, pasos y verificación. El agente las pasa por Not started → In progress → In revision; el usuario las revisa y las pasa a Done. La regla `.cursor/rules/kanban-notion.mdc` lo hace obligatorio.
- **Consecuencias**:
  - Positivas: el estado del proyecto se ve de un vistazo y lo pendiente del usuario queda escrito en cada tarjeta.
  - Negativas: depende del conector de Notion en Cursor; el historial técnico sigue en git y los dos pueden desincronizarse.

## ADR-023: GTK con adw-gtk3 y la paleta del tema
- **Fecha**: 2026-10-04
- **Contexto**: Thunar (y el resto de apps GTK) no cambiaba de color con el tema: `Adwaita-dark` trae los colores compilados y no se pueden redefinir. Se evaluó cambiar a Dolphin (esquema de color de KDE generado), pero suma dependencias de KDE/Qt y una configuración de Qt aparte, sin ganar nada en miniaturas ni en "Abrir con".
- **Decisión**: Mantener Thunar y usar `adw-gtk3-dark`, que define sus colores como variables. `utils/aplicar-tema.sh` genera el tema GTK `~/.local/share/themes/dotfiles-tema` (importa `adw-gtk3-dark` y redefine la paleta) y `config/gtk-4.0/gtk.css` para las apps de libadwaita. Al aplicar un tema cambia el nombre del tema GTK en dconf y vuelve, para que las ventanas abiertas lo relean. GTK2 sigue con `Adwaita-dark`.
- **Consecuencias**:
  - Positivas: Thunar y las apps GTK3 cambian de color al momento con `SUPER + F2`; las GTK4/libadwaita (pwvucontrol) al reabrirlas.
  - Negativas: el tema GTK vive fuera del repo y depende de que exista `adw-gtk3` (si falta, cae a Adwaita oscuro sin colores y avisa); nwg-look puede sobrescribir `gtk-theme-name`.

## ADR-024: Color de las carpetas en cada tema
- **Fecha**: 2026-10-04
- **Contexto**: Papirus trae las carpetas en ~25 colores y elige uno con enlaces (`folder.svg -> folder-blue.svg`) fijados al instalar. `papirus-folders` los cambia escribiendo en el tema, que en NixOS es de solo lectura; un `override` del paquete obligaría a `nix-switch` en cada cambio de tema.
- **Decisión**: Variable `COLOR_CARPETAS` en cada tema. `utils/aplicar-tema.sh` genera `~/.local/share/icons/dotfiles-iconos`, que hereda de `ICONOS` y solo contiene enlaces a las carpetas del color elegido (sigue las cadenas de alias, como `folder-downloads`); GTK usa ese tema de iconos y Rofi/Mako siguen con `ICONOS`. Se regenera solo si cambian el color o la versión de Papirus.
- **Consecuencias**:
  - Positivas: las carpetas cambian con `SUPER + F2`, en vivo en Thunar.
  - Negativas: solo funciona con temas de iconos Papirus (con otros avisa y deja las carpetas como están); el tema de iconos vive fuera del repo.

## ADR-025: Usuario por equipo y Kubernetes local en desarrollo
- **Fecha**: 2026-10-05
- **Contexto**: La PC de admisión (`pc-admision-jorge`) usa el usuario `admision` y arranca con systemd-boot; los módulos tenían `nova` fijo. Su configuración antigua incluía la capa de Kubernetes local (Kind + Skaffold) con dominios `*.admision.dev` en `/etc/hosts`.
- **Decisión**: Opción `dotfiles.usuario` en `base.nix` (por defecto `nova`); los módulos usan `users.users.${config.dotfiles.usuario}`. `pc-admision-jorge` la fija en `admision`, mantiene systemd-boot (el tema de GRUB de `tema.nix` no aplica) y define sus aliases de infraestructura (`k-prod`, `open-conexion`). Kind, Skaffold, `kubectl`, `gnumake`, los dominios locales y el aumento de inotify van en `desarrollo.nix`, para todos los equipos que lo usan.
- **Consecuencias**:
  - Positivas: los mismos módulos sirven para cualquier usuario; el entorno de Kubernetes local es igual en todas las máquinas de desarrollo.
  - Negativas: el repo sigue debiendo estar en `~/dotfiles` del usuario; los dominios de admisión apuntan a `127.0.0.1` en todas las máquinas con `desarrollo.nix`.

## ADR-026: Cursor del color de cada tema
- **Fecha**: 2026-10-09
- **Contexto**: Todos los temas usaban el cursor celeste (`catppuccin-mocha-sky-cursors`) aunque su acento fuera rojo, rosa o dorado. Además `XCURSOR_THEME` lo fija Nix en cada `nix-switch`, así que las apps abiertas tras cambiar de tema con `SUPER + F2` seguían con el cursor anterior.
- **Decisión**: `escritorio.nix` instala una variante Catppuccin Mocha por tema (Sky, Red, Pink, Blue, Yellow, Mauve) y cada tema elige la de su acento en `CURSOR`. `hyprland.conf` vuelve a definir `XCURSOR_*`/`HYPRCURSOR_*` con `$cursor` (Hyprland reaplica `env` en cada recarga). Si el cursor del tema no está instalado, `aplicar-tema.sh` avisa y mantiene el actual.
- **Consecuencias**:
  - Positivas: el cursor cambia con el tema, en vivo y en las apps nuevas, sin `nix-switch`.
  - Negativas: los colores de Catppuccin son pastel y no coinciden exactamente con el acento; un tema nuevo con otro color necesita añadir su variante en `escritorio.nix` y hacer `nix-switch`; las apps abiertas antes del cambio que no leen dconf conservan el cursor anterior.

## ADR-027: Números de workspace propios con tooltip de sus ventanas
- **Fecha**: 2026-10-09
- **Contexto**: Se quería ver qué ventanas tiene cada workspace al pasar el ratón por su número en Waybar, sin que ocupen espacio en la barra y sin cambiar el clic. El módulo nativo `hyprland/workspaces` (Waybar 0.15) no tiene tooltip en el número; su modo taskbar sí lo tiene, pero en iconos que ocupan espacio y cuyo clic enfoca la ventana, y GTK3 no permite esconderlos encima del número.
- **Decisión**: `config/waybar/scripts/espacios.sh` reemplaza al módulo nativo (queda comentado). Un módulo oculto (`custom/workspaces`) lee el socket de eventos de Hyprland con `nc -U`, agrupa las ráfagas (50 ms), calcula con `hyprctl` el estado de los workspaces 1–10 (monitor, activo, visible, urgente, títulos) y lo guarda en `/tmp/espacios_$USER/`; si cambió, manda `SIGRTMIN+8` a Waybar. Diez módulos `custom/workspace#<n>` en `group/workspaces` muestran su número solo en la barra de su monitor (`WAYBAR_OUTPUT_NAME`), con el tooltip y las clases `active`, `visible`, `urgent` y `empty`; el clic hace `hyprctl dispatch workspace <n>`. Waybar abre un proceso de escucha por barra; `flock` deja trabajar a uno y el otro espera.
- **Consecuencias**:
  - Positivas: el número se ve y se comporta igual que antes (mismo tamaño y estilos) y el tooltip lista las ventanas al momento; sin dependencias nuevas.
  - Negativas: solo muestra los workspaces 1–10 (los de los atajos) y no los especiales; más código propio que mantener; con la rueda sobre los números no se cambia de workspace (en el nativo ya estaba desactivado).

## ADR-028: Mover ventanas con una lógica propia (SUPER + SHIFT + flechas)
- **Fecha**: 2026-10-06
- **Contexto**: Con dos ventanas lado a lado, `SUPER + SHIFT + ↑/↓` no hacía nada y `←/→` solo las cambiaba de lado. `movewindow` de dwindle re-inserta la ventana junto a la vecina (vuelve a quedar lado a lado), sin vecina ni monitor en esa dirección reordena el mosaico, y dwindle elige la orientación de cada división por la proporción del hueco: en un monitor ancho dos ventanas nunca quedan apiladas.
- **Decisión**: `utils/mover-ventana.sh l|r|u|d` aplica la misma regla con cualquier número de ventanas, leyendo la geometría con `hyprctl clients`: (1) si hay una ventana en esa dirección, se intercambia con ella (`swapwindow`); (2) si no la hay y la ventana no ocupa todo ese borde, la lleva al borde a todo lo ancho (arriba/abajo) o a todo lo alto (izquierda/derecha) con `layoutmsg movetoroot` + `togglesplit` + `swapsplit`, y gira las divisiones de las demás que quedaron en franjas (deduce la estructura por los cortes de la geometría); (3) si ya ocupa el borde o está sola, pasa al monitor de al lado, y si no hay monitor ahí no hace nada. Flotantes y pantalla completa siguen con `movewindow`. `hyprland.conf` activa `dwindle:preserve_split`, sin el cual Hyprland deshace la orientación elegida al recalcular.
- **Consecuencias**:
  - Positivas: dos ventanas se pueden apilar y volver a poner lado a lado; con 3 o 4 el comportamiento es predecible (cambiar, ir al borde, otro monitor) y repetir la tecla en el borde ya no desordena el mosaico.
  - Negativas: con `preserve_split` las divisiones ya no se re-orientan solas al cerrar ventanas o cambiar de monitor (una pareja apilada sigue apilada); para pasar al otro monitor con `←/→` puede hacer falta una pulsación más (primero va al borde); al enderezar el resto el foco salta un instante a otra ventana.

## ADR-029: `nix-config` como menú en terminal
- **Fecha**: 2026-10-09
- **Contexto**: El alias `nix-config` solo abría `nixos/equipos/<equipo>/default.nix`. Con el sistema partido en módulos, lo que se edita a mano está repartido (paquetes y alias en cada módulo, módulos activos en `imports` del equipo) y los equipos no tenían sección de paquetes ni alias propios.
- **Decisión**: `nix-config` ejecuta `utils/nix-config.sh <equipo>`, un menú en bash puro (no hay `fzf`, `gum` ni `dialog`). Ofrece: activar o quitar módulos (comenta o descomenta su línea en `imports`; `base` siempre activo), los paquetes y alias del equipo (si no existen, crea la sección antes de `system.stateVersion` y añade `pkgs` a los argumentos) y cada módulo con su descripción (línea 2, `# NOMBRE: descripción`). Dentro de un archivo lista sus partes, detectadas por patrón: banners de una o tres líneas y bloques conocidos (`environment.systemPackages`, `shellAliases`, fuentes, firewall…), y abre `micro` en esa línea. Avisa de los archivos de `nixos/` cambiados desde que se abrió o desde el último switch y ofrece `nixos-rebuild switch` y `git diff`.
- **Consecuencias**:
  - Positivas: sin dependencias nuevas; un módulo nuevo aparece solo en el menú; se llega a cada parte sin buscar en qué archivo está.
  - Negativas: las partes dependen de seguir las convenciones (banners, línea 2 del módulo); el aviso de cambios sin aplicar solo ve lo editado en esa sesión del menú.

## ADR-030: Las notificaciones duran 20 segundos y el historial se abre con SUPER + F3
- **Fecha**: 2026-10-18
- **Contexto**: Mako no fijaba un tiempo (`default-timeout` en 0) y respetaba el que pidiera cada aplicación, así que unas se quedaban y otras desaparecían en pocos segundos. El historial (`makoctl history`) guardaba 5 y no había un atajo para abrirlo. La config de Mako la genera el tema y la comparten todas las PCs con escritorio.
- **Decisión**: `aplicar-tema.sh` escribe `default-timeout=20000`, `ignore-timeout=1` (20 s para todas, también las críticas) y `max-history=100`. `SUPER + F3` (`utils/historial-notificaciones.sh`, también en la lista de `SUPER + F1`) abre ese historial en Rofi; Enter vuelve a mostrar la elegida.
- **Consecuencias**:
  - Positivas: el mismo tiempo en todas las máquinas, sin depender de la aplicación; se puede recuperar lo que ya se cerró, con el teclado o desde la lista de atajos.
  - Negativas: una notificación que pedía quedarse hasta leerla también desaparece a los 20 s.

## ADR-031: SUPER + F4 gestiona categorías de notificaciones (IA, Celular, Sistema)
- **Fecha**: 2026-10-26 (actualizado 2026-11-08)
- **Contexto**: Con Mako en marcha no había forma de apartar las notificaciones un momento ni discriminar entre avisos críticos de IA, mensajes del celular (Valent) y notificaciones generales del sistema.
- **Decisión**: `SUPER + F4` ejecuta `utils/gestionar-notificaciones.sh`, abriendo un menú Rofi con checkboxes que permite alternar independientemente las categorías **IA** (`app-name=ia`), **Celular** (`app-name=Valent`), y **Sistema** (usando internamente `mode=ocultas` en Mako), además de alternar el reenvío de avisos de la PC al celular por Valent y cambiar la voz neuronal de Piper. `aplicar-tema.sh` preserva estos filtros invocando `--solo-reglas`.
- **Consecuencias**:
  - Positivas: control granular por categorías; permite tener visibles solo avisos de IA y celular mientras el resto del sistema permanece en silencio; toggle rápido de reenvío de Valent sin abrir su interfaz gráfica.
  - Negativas: las notificaciones ocultas siguen su temporizador de 20 s en Mako y caducan si no se consultan desde el historial (`SUPER + F3`).

## ADR-032: Módulo `desarrollo-apps.nix` para desarrollo multiplataforma (Flutter, móvil y escritorio)
- **Fecha**: 2026-11-05
- **Contexto**: El entorno contaba con herramientas generales en `desarrollo.nix` (Docker, Kubernetes, VS Code), pero Flutter estaba instalado de forma imperativa en `nix-env` y no existían SDKs, depuración móvil (ADB) ni toolchain estructurada para desarrollo de aplicaciones móviles y de escritorio en NixOS. Se requería un módulo centralizado activo tanto para la máquina de admisión (`pc-admision-jorge`) como para la de casa (`pc-asus`).
- **Decisión**: Se creó `nixos/modulos/desarrollo-apps.nix`, importado en `pc-admision-jorge`, `pc-asus` y `plantilla`. Centraliza: (1) Flutter SDK y Dart; (2) Herramientas móviles Android (`android-tools` con `adb`, `android-studio` en entorno FHS, OpenJDK 17 y preconfiguración de `JAVA_HOME`, `ANDROID_HOME` y `ANDROID_SDK_ROOT`); (3) Toolchain de compilación de aplicaciones de escritorio Linux nativas (`clang`, `cmake`, `ninja`, `pkg-config`, `gtk3`, `glib`); (4) Chromium con `CHROME_EXECUTABLE` para la toolchain web de Flutter; (5) Aliases útiles para inspección y depuración inalámbrica (`adb-devices`, `adb-tcpip`, `flutter-doctor`). En NixOS 26.05 con systemd 258, el acceso a dispositivos USB Android no requiere grupos obsoletos como `adbusers` ni opciones removidas como `programs.adb`.
- **Consecuencias**:
  - Positivas: 100% declarativo y reproducible entre máquinas; Flutter y Android Studio quedan configurados con un solo rebuild; soporte simultáneo para probar en celulares físicos por cable/WiFi o como apps de escritorio Linux nativas.
  - Negativas: La primera compilación o descarga de paquetes de Android Studio y Chromium requiere espacio adicional en disco en `/nix/store`.

## ADR-033: Asistente de voz Jarvis con widget de bola de energía flotante en Hyprland
- **Fecha**: 2026-11-12
- **Contexto**: Se requería un asistente de voz interactivo ("Jarvis") integrado al escritorio NixOS / Hyprland que permitiera dictar comandos por voz, ejecutarlos en proyectos, terminal o agentes de IA, y recibir respuesta hablada por altavoces, acompañado de una interfaz visual tipo reactor arc / bola de energía reactiva en la esquina inferior derecha.
- **Decisión**: Se implementó una arquitectura en capas (posteriormente modularizada como **Bugsito** en ADR-034):
  1. **Disparador y Atajo**: `SUPER + SPACE` (Hyprland `bind` en `config/hypr/hyprland.conf` y `utils/atajos.txt`) ejecuta `utils/bugsito.sh` (con alias `utils/jarvis.sh`). Funciona en modo toggle: la primera pulsación abre el asistente e inicia la captura; pulsar `Espacio` (o `SUPER + SPACE` de nuevo) finaliza la grabación y procesa la orden; `Escape` cancela.
  2. **Interfaz Gráfica Wayland (Widget "Bola de Energía")**: Utiliza GTK3 + `GtkLayerShell` (capa `OVERLAY`, anclada en la esquina inferior derecha `BOTTOM + RIGHT` encima de Waybar) con Cairo para renderizar en tiempo real un reactor de energía reactivo con núcleo de plasma, anillos giratorios segmentados y ondas de pulso que adoptan los colores del tema activo (`tema/tema.conf`).
  3. **STT Local Ultrarrápido**: Transcripción mediante `whisper-cpp` (`pkgs.whisper-cpp` en `nixos/modulos/ia.nix`) con el modelo `ggml-base.bin` multilingüe en `~/.local/share/whisper/`, permitiendo reconocimiento en español en menos de 1 segundo sin llamadas a nubes de terceros.
  4. **Orquestador Inteligente**: Enruta según la intención hacia:
     - Terminal activa: inyección directa de comandos mediante `wtype` (ej. "escribe en la terminal git status").
     - Proyectos y editores: apertura de repositorios en `~/Proyectos/` o `~/dotfiles` en Cursor, Sublime o Kitty.
     - Control del sistema: lanzamiento de navegador, apps, bloqueo (`hyprlock`) o volumen (`wpctl`).
     - Agentes / IA: consultas a LLMs con respuestas concisas para TTS.
  5. **Respuesta por Voz (TTS)**: Respuestas habladas automáticas mediante `utils/voz.sh` (Piper TTS neuronal).
- **Consecuencias**:
  - Positivas: Flujo de voz hands-free rápido y fluido; widget estético que no bloquea el foco del usuario; procesamiento de audio 100% local o en red privada vía Tailscale.
  - Negativas: Requiere que `whisper-cli` y el modelo GGML estén descargados localmente (~141 MB).

## ADR-034: Separación de Jarvis como proyecto independiente `bugsito` con motor Multi-LLM Genkit
- **Fecha**: 2026-11-24
- **Contexto**: Se necesitaba separar la esencia del asistente de voz Jarvis en su propio repositorio público (`github.com/Giovanni1906/bugsito`, renombrado a **Bugsito**) para poder evolucionar su modelo y sus capacidades como un proyecto independiente y reutilizarlo en otras PCs, sin perder la integración profunda con el ecosistema `dotfiles` (temas dinámicos `tema.conf`, síntesis de voz `voz.sh` y variables de `.env`). Además, debía incorporar configuración propia de LLMs mediante **Firebase Genkit** soportando tanto modo local por IP como modo por Token.
- **Decisión**:
  1. **Repositorio Independiente (`Giovanni1906/bugsito`)**: Se estructuró el paquete modular en `~/Proyectos/bugsito` con `flake.nix`, `pyproject.toml`, `genkit/` (flujo `bugsitoVoiceFlow` en TypeScript con `@genkit-ai/googleai`, `genkitx-ollama`, `genkitx-openai`) y cliente Python (`bugsito/llm/genkit_client.py`, `bugsito/ui/orb.py`, `bugsito/audio/`, `bugsito/orchestrator/`).
  2. **Motor Multi-LLM con Genkit**: Soporta tres modos configurables en `~/.config/bugsito/config.toml` y `~/.config/bugsito/.env`:
     - `local`: conexión por IP/Tailscale a servidores Ollama (`mac-ollama` deduciendo la IP de `CONTEXT_HUB_URL`, o `local-ollama` en `127.0.0.1:11434`) y servidores compatibles con OpenAI.
     - `token`: conexión mediante API Key / Token a modelos cloud con Genkit (`gemini`, `openai`, `groq`, `deepseek`, `anthropic`).
     - `auto`: intenta el perfil activo y aplica fallback automático según `fallback_order`.
  3. **Integración en `dotfiles` e `init.sh`**:
     - `config/bugsito/config.toml` guarda la configuración adaptada a `dotfiles` (conectada a `~/dotfiles/tema/tema.conf` y `~/dotfiles/utils/voz.sh`) y se enlaza en `~/.config/bugsito/config.toml`.
     - `init.sh` incluye `sincronizar_bugsito` (y el paso `./init.sh bugsito`), preguntando interactivamente (`[S/n]`) si se desea instalar/sincronizar Bugsito en `~/Proyectos/bugsito` y ejecutando `scripts/install-client.sh --non-interactive`.
     - `utils/bugsito.sh` (y el alias `utils/jarvis.sh`) actúa como puente ligero desde el atajo `SUPER + SPACE` de Hyprland.
- **Consecuencias**:
  - Positivas: Bugsito evoluciona en su propio repositorio público con soporte para cualquier PC Linux (con o sin `dotfiles`, Wayland LayerShell o X11 flotante, Piper propio o `voz.sh`) y flexibilidad total de LLMs (IP local o Token vía Genkit), manteniendo 100% de la integración estética y funcional en NixOS.
  - Negativas: Requiere clonar `~/Proyectos/bugsito` (automatizado desde `./init.sh`).

## ADR-035: Grabación de pantalla continua multimonitor para Hyprland sin cortes por workspace (`wf-recorder`)
- **Fecha**: 2026-11-18
- **Contexto**: El sistema carecía de un grabador de pantalla configurado. El usuario reportó que las grabaciones previas se cortaban al cambiar de workspace en Hyprland (del 1 al 2, 10, etc.), causado por atar la captura a ventanas o regiones que se desmapean al salir del escritorio virtual, o por geometrías cruzadas en multimonitor.
- **Decisión**: Se integró `pkgs.wf-recorder` en `nixos/modulos/escritorio.nix` y se desarrolló `utils/grabar-pantalla.sh`:
  1. **Captura por Salida Física (`-o OUTPUT`)**: Al capturar la salida de pantalla directamente mediante `wlr-screencopy-unstable-v1`, los cambios de workspace (`SUPER + 1-9,0`) ocurren dentro del mismo flujo de renderizado del compositor sin interrumpir el stream ni cerrar el contenedor MP4.
  2. **Multimonitor y Áreas**: Menú Rofi dinámico para elegir: pantalla enfocada/actual, monitor específico (`DP-3`, `DP-2`), ambas pantallas combinadas (captura paralela sincronizada con ensamblado panorámico automático vía `ffmpeg hstack`) o recorte por ratón (`slurp`).
  3. **Opciones de Audio**: Soporta micrófono (`@DEFAULT_SOURCE@`), sonido del sistema (`@DEFAULT_SINK@.monitor`) o video mudo.
  4. **Atajo Toggle Global**: `SUPER + SHIFT + R` en `config/hypr/hyprland.conf` y `utils/atajos.txt`. Al presionar inicia el menú; al presionar mientras graba, finaliza la grabación limpiamente con `SIGINT` (cerrando el contenedor MP4 sin corrupción), notifica ruta/peso/duración y emite sonido de confirmación en `~/Vídeos/Grabaciones/`.
- **Consecuencias**:
  - Positivas: Cero interrupciones al cambiar de workspace; soporte completo para configuraciones de uno o dos monitores; formato universal H.264 `yuv420p`.
  - Negativas: Ninguna.

## ADR-036: El Nest Audio habla frases y no sustituye el audio del PC
- **Fecha**: 2026-11-28
- **Contexto**: El Nest Audio "Oficina" debía anunciar a Bugsito y las notificaciones habladas sin convertirse en la salida de audio del sistema, sin modificar el dispositivo y sin tocar la red WiFi principal. Google Cast es el protocolo oficial de reproducción. El micrófono del Nest sigue perteneciendo al Asistente de Google: no hay una API local para llevar ese audio a Bugsito sin reemplazar Google.
- **Decisión**: En `pc-asus`, `dotfiles.nest.enable` instala `catt` y publica el nombre Cast en `/etc/dotfiles/nest.conf`. No se guarda la IP. `utils/voz.sh --bugsito` castea un mp3 por el puerto TCP 8910 solo si `catt info` informa `IDLE` o `UNKNOWN`. Una notificación (`--notificacion`) sale igual aunque haya música: baja 15 puntos el volumen maestro, dice el aviso y devuelve el volumen. Cast no mezcla la voz encima de YouTube Music; si `catt save` puede guardar la sesión, la restaura al terminar. `SUPER + F4` guarda `nest_bugsito` y `nest_notif` en `~/.config/dotfiles/voz.conf` (ausente = activo). El pitido y la vista previa de voz siguen en local.
- **Consecuencias**:
  - Positivas: el Nest conserva YouTube Music, el Asistente y el resto de funciones de Google; el PC no pierde su audio; cada máquina que no activa la opción no instala `catt`.
  - Negativas: hace falta `nixos-rebuild switch` para abrir el puerto 8910. No se puede dictar a Bugsito desde el micrófono del Nest.

## ADR-038: El simulador Android sale del SDK de Nix, no de sdkmanager
- **Fecha**: 2026-11-29
- **Contexto**: `flutter emulators` no encontraba ningún AVD: `~/Android/Sdk` tenía plataformas y build-tools, pero no `emulator/` ni `system-images/`. El `aapt` de ese SDK es un binario dinámico genérico y NixOS lo rechaza (`stub-ld`); lo mismo le pasaría a un emulador bajado con `sdkmanager`. Las apps de taxi (`probar-apps-local.sh`) abren el primer AVD que liste Flutter y, si no hay, se quedan en `--apk`.
- **Decisión**: `desarrollo-apps.nix` construye un SDK con `androidenv.composeAndroidPackages`: emulador parcheado por Nix e imagen Google APIs x86_64 de API 35 (una ABI, sin NDK ni cmake). La ruta queda en `/etc/dotfiles/android-simulador-sdk` y en el alias `android-simulador`. `utils/android-simulador.sh` enlaza `emulator/` y la imagen dentro de `~/Android/Sdk` (para que Flutter los vea junto al SDK que ya usa el usuario), crea el AVD `pixel` con 2048 MB de RAM y teclado, y lo abre con `QT_QPA_PLATFORM=xcb`. `init.sh` ejecuta `preparar` después de cada `nixos-rebuild switch` si el archivo de ruta existe.
- **Consecuencias**:
  - Positivas: `flutter emulators` lista `pixel` y el binario arranca en NixOS con KVM; el resto del SDK de Android Studio en el home no se sustituye.
  - Negativas: la imagen pesa unos 1,7 GB en el store. Hace falta `nix-switch` (o `dotfiles-actualizar`) para instalarla. El enlace del home apunta al store de la generación actual: si se borra sin volver a preparar, Flutter deja de ver el emulador.
