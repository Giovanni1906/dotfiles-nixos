#!/usr/bin/env bash
# =============================================================================
# INSTALADOR Y ACTUALIZADOR DE LOS DOTFILES
# =============================================================================
# Uso: ./init.sh [paso] [opciones]
#
#   (sin paso) | todo [equipo]  Máquina nueva: usuario, sistema, apps y red
#   usuario                     Enlaces de config/, tema, permisos, context-hub, bugsito y archivos locales
#   sistema [equipo]            /etc/nixos usa el equipo del repo + nixos-rebuild switch
#   modulos [equipo]            Elige qué módulos activar/desactivar en un equipo
#   bugsito                     Instala o actualiza el asistente de voz Bugsito (antes Jarvis) en ~/Proyectos/bugsito
#   apps                        Zen Browser (Flatpak) y Thorium (AppImage), si faltan
#   red                         Inicia sesión en Tailscale, si no hay sesión
#   actualizar                  git pull (dotfiles + context-hub + bugsito) + usuario + sistema (alias dotfiles-actualizar)
#   nuevo-equipo <nombre>       Crea nixos/equipos/<nombre> desde la plantilla
#
#   --simular                   Muestra lo que haría con sudo, sin ejecutarlo
#   -h, --help                  Esta ayuda
#
# Se puede ejecutar las veces que haga falta: cada paso comprueba antes de cambiar
# algo y lo que reemplaza lo respalda en ~/.local/state/dotfiles/respaldo/.

set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FECHA="$(date +%Y%m%d-%H%M%S)"
RESPALDO="$HOME/.local/state/dotfiles/respaldo/$FECHA"
THORIUM_URL="https://github.com/Alex313031/Thorium/releases/download/M128.0.6613.189/Thorium_Browser_128.0.6613.189_AVX2.AppImage"
CONTEXT_HUB_REPO="https://github.com/Giovanni1906/context-hub.git"
BUGSITO_REPO="https://github.com/Giovanni1906/bugsito.git"
SIMULAR=0
AVISOS=()
MODULOS_ORDEN=(escritorio tema desarrollo desarrollo-apps remoto ia multimedia juegos)
MODULOS_YA_CONFIGURADOS=0

# Flakes requeridos para evaluar módulos como ia.nix (builtins.getFlake)
export NIX_CONFIG="${NIX_CONFIG:-} experimental-features = nix-command flakes"

# --- SALIDA ---
titulo() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()     { printf '  \033[32m✓\033[0m %s\n' "$*"; }
aviso()  { printf '  \033[33m!\033[0m %s\n' "$*"; AVISOS+=("$*"); }
error()  { printf '\n\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

ayuda() { sed -n '5,21p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# --- SUDO ---
SUDO_ACTIVO=0
pedir_sudo() {
    [ "$SIMULAR" = 1 ] && return
    [ "$SUDO_ACTIVO" = 1 ] && return
    sudo -v || error "Se necesita sudo para este paso"
    # Mantiene sudo vivo mientras dure el script
    while true; do sudo -n true; sleep 50; kill -0 "$$" 2> /dev/null || exit; done 2> /dev/null &
    SUDO_ACTIVO=1
}
como_root() {
    if [ "$SIMULAR" = 1 ]; then printf '  [simular] sudo %s\n' "$*"; else sudo "$@"; fi
}
# Escribe stdin en un archivo de root
escribir_root() {
    if [ "$SIMULAR" = 1 ]; then
        printf '  [simular] escribir %s:\n' "$1"; sed 's/^/      /'
    else
        sudo tee "$1" > /dev/null
    fi
}

# --- HARDWARE ---
# Quita del hardware-configuration.nix los montajes temporales (contenedores de Docker,
# overlay, fuse, /run): nixos-generate-config copia todo lo montado en ese momento y,
# al arrancar, esos montajes fallan y el sistema entra en modo de emergencia.
limpiar_hardware() {
    awk '
        /^[[:space:]]*fileSystems\."/ { bloque = $0 "\n"; abierto = 1; next }
        abierto {
            bloque = bloque $0 "\n"
            if ($0 ~ /^[[:space:]]*};/) {
                abierto = 0
                if (bloque ~ /fileSystems\."\/(var\/lib\/(docker|containers)|run|var\/run|tmp)\// ||
                    bloque ~ /fsType = "(overlay|fuse[^"]*)"/)
                    saltar_vacia = 1
                else
                    printf "%s", bloque
            }
            next
        }
        saltar_vacia && /^[[:space:]]*$/ { saltar_vacia = 0; next }
        { saltar_vacia = 0; print }
    '
}

# --- ENLACES ---
# Enlaza $1 en $2. Si $2 ya existe y no es el enlace correcto, lo mueve al respaldo.
enlazar() {
    local origen="$1" destino="$2"
    if [ -L "$destino" ] && [ "$(readlink "$destino")" = "$origen" ]; then
        return
    fi
    if [ -L "$destino" ]; then
        rm "$destino"
    elif [ -e "$destino" ]; then
        mkdir -p "$RESPALDO"
        mv "$destino" "$RESPALDO/"
        ok "Respaldado ${destino/#$HOME/\~} en ${RESPALDO/#$HOME/\~}"
    fi
    mkdir -p "$(dirname "$destino")"
    ln -s "$origen" "$destino"
    ok "Enlazado ${destino/#$HOME/\~}"
}

# =============================================================================
# EQUIPOS (nixos/equipos/<nombre>)
# =============================================================================

equipos_del_repo() {
    find "$DOTFILES/nixos/equipos" -mindepth 1 -maxdepth 1 -type d ! -name plantilla -printf '%f\n' | sort
}

# Equipo que usa esta máquina según /etc/nixos/configuration.nix
equipo_actual() {
    local conf=/etc/nixos/configuration.nix destino
    if [ -L "$conf" ]; then
        # Instalación antigua: enlace a nixos-<equipo>/configuration.nix del repo
        destino=$(readlink "$conf")
        if [[ "$destino" =~ /nixos-([a-z0-9-]+)/configuration\.nix$ ]]; then
            printf '%s' "${BASH_REMATCH[1]}"
        fi
    elif [ -f "$conf" ]; then
        grep -oP 'nixos/equipos/\K[a-z0-9-]+' "$conf" 2> /dev/null | head -1 || true
    fi
}

# Devuelve el nombre del equipo: el argumento, el de /etc/nixos o el que elija el usuario
elegir_equipo() {
    local equipo="${1:-}"
    [ -n "$equipo" ] || equipo=$(equipo_actual)
    if [ -z "$equipo" ]; then
        [ -t 0 ] || error "Indica el equipo: ./init.sh sistema <equipo>"
        local opciones
        mapfile -t opciones < <(equipos_del_repo)
        printf '  ¿Qué equipo es esta máquina?\n' >&2
        PS3="  Número: "
        select opcion in "${opciones[@]}" "Nuevo equipo..."; do
            [ -n "$opcion" ] && break
        done
        if [ "$opcion" = "Nuevo equipo..." ]; then
            read -rp "  Nombre del equipo nuevo (ej. laptop-hp): " equipo
        else
            equipo="$opcion"
        fi
    fi
    printf '%s' "$equipo"
}

# --- MÓDULOS DE UN EQUIPO ---
modulo_activo() {
    local m="$1" archivo="$2"
    grep -qE "^[[:space:]]*\.\./\.\./modulos/$m\.nix" "$archivo"
}

alternar_modulo_equipo() {
    local m="$1" archivo="$2"
    [ "$m" != "base" ] || return
    if modulo_activo "$m" "$archivo"; then
        sed -i -E "s|^([[:space:]]*)(\.\./\.\./modulos/$m\.nix)|\1# \2|" "$archivo"
    elif grep -qE "^[[:space:]]*#[[:space:]]*\.\./\.\./modulos/$m\.nix" "$archivo"; then
        sed -i -E "s|^([[:space:]]*)#[[:space:]]*(\.\./\.\./modulos/$m\.nix)|\1\2|" "$archivo"
    else
        sed -i -E "/^[[:space:]]*\];/i\\    ../../modulos/$m.nix" "$archivo"
    fi
}

resumen_modulos() {
    local archivo="$1"
    local m activos=() inactivos=() str_activos="" str_inactivos=""
    [ -f "$archivo" ] || return
    for m in base "${MODULOS_ORDEN[@]}"; do
        if modulo_activo "$m" "$archivo"; then
            activos+=("$m")
        else
            inactivos+=("$m")
        fi
    done
    if [ "${#activos[@]}" -gt 0 ]; then
        printf -v str_activos '%s, ' "${activos[@]}"
        printf '  \033[32m✓\033[0m Módulos activos: %s\n' "${str_activos%, }"
    fi
    if [ "${#inactivos[@]}" -gt 0 ]; then
        printf -v str_inactivos '%s, ' "${inactivos[@]}"
        printf '  \033[2m  (Desactivados: %s)\033[0m\n' "${str_inactivos%, }"
    fi
}

seleccionar_modulos_equipo() {
    local equipo="$1"
    local archivo="$DOTFILES/nixos/equipos/$equipo/default.nix"
    [ -f "$archivo" ] || error "No encuentro la configuración de '$equipo' ($archivo)"

    local op i m marca desc
    while true; do
        printf '\n\033[1;36m==> Módulos de %s\033[0m\n' "$equipo"
        printf '  Escribe el número para activar/desactivar (Enter para guardar y continuar):\n\n'
        printf '      \033[32m[✓]\033[0m %-15s %s\n' "base" "sistema base (requerido siempre)"
        i=1
        for m in "${MODULOS_ORDEN[@]}"; do
            desc=$(sed -n '2s/^# [^:]*: *//p' "$DOTFILES/nixos/modulos/$m.nix" 2>/dev/null || true)
            if modulo_activo "$m" "$archivo"; then
                marca='\033[32m[✓]\033[0m'
            else
                marca='\033[2m[ ]\033[0m'
            fi
            printf '  %2d) %b %-15s %s\n' "$i" "$marca" "$m" "$desc"
            i=$((i + 1))
        done
        printf '\n'
        read -rp "  Número a alternar (Enter para guardar): " op
        [ -n "$op" ] || break
        if [[ "$op" =~ ^[0-9]+$ ]] && [ "$op" -ge 1 ] && [ "$op" -le "${#MODULOS_ORDEN[@]}" ]; then
            m="${MODULOS_ORDEN[$((op - 1))]}"
            alternar_modulo_equipo "$m" "$archivo"
        else
            printf '  \033[33mOpción no válida: %s\033[0m\n' "$op"
        fi
    done
    ok "Módulos guardados en nixos/equipos/$equipo/default.nix"
}

nuevo_equipo() {
    local nombre="$1" destino="$DOTFILES/nixos/equipos/$1" version
    [[ "$nombre" =~ ^[a-z0-9][a-z0-9-]*$ ]] || error "Nombre de equipo inválido: '$nombre' (minúsculas, números y guiones)"
    [ "$nombre" != "plantilla" ] || error "'plantilla' está reservado"
    if [ -e "$destino" ]; then
        ok "El equipo $nombre ya existe"
        return
    fi
    # stateVersion: la de la instalación de esta máquina (configuration.nix del instalador)
    version=$(grep -oP 'system\.stateVersion\s*=\s*"\K[0-9.]+' /etc/nixos/configuration.nix 2> /dev/null || true)
    [ -n "$version" ] || version=$(nixos-version | cut -d. -f1,2)
    mkdir -p "$destino"
    sed -e "s/@EQUIPO@/$nombre/g" -e "s/@VERSION@/$version/g" -e "s/@USUARIO@/$USER/g" \
        "$DOTFILES/nixos/equipos/plantilla/default.nix" > "$destino/default.nix"
    ok "Creado nixos/equipos/$nombre (stateVersion $version, usuario $USER)"
    if [ ! -d /sys/firmware/efi ]; then
        sed -i 's/efiSupport = true;/efiSupport = false;/' "$destino/default.nix"
        sed -i 's/boot\.loader\.efi\.canTouchEfiVariables = true;/# boot.loader.efi.canTouchEfiVariables = false;/' "$destino/default.nix"
        aviso "Máquina en modo BIOS: se ajustó boot.loader.grub sin EFI en nixos/equipos/$nombre/default.nix"
    fi

    if [ -t 0 ]; then
        local r=""
        read -rp "  ¿Deseas elegir qué módulos activar para $nombre ahora? [S/n] " r
        if [[ ! "$r" =~ ^[nN] ]]; then
            seleccionar_modulos_equipo "$nombre"
            MODULOS_YA_CONFIGURADOS=1
        fi
    fi
    aviso "Revisa los módulos que importa nixos/equipos/$nombre/default.nix y súbelo con git"
}

# =============================================================================
# PASOS
# =============================================================================

paso_usuario() {
    titulo "Usuario: config/, tema y archivos locales"
    mkdir -p "$HOME/.config" "$HOME/Imágenes/CapturasPantalla"

    for app in hypr waybar kitty rofi mako fastfetch gtk-3.0 gtk-4.0 lazydocker; do
        enlazar "$DOTFILES/config/$app" "$HOME/.config/$app"
    done
    enlazar "$DOTFILES/config/gtkrc-2.0" "$HOME/.gtkrc-2.0"
    enlazar "$DOTFILES/config/gtkrc-2.0" "$HOME/.config/gtkrc"
    enlazar "$DOTFILES/applications/notion.desktop" "$HOME/.local/share/applications/notion.desktop"
    enlazar "$DOTFILES/applications/notion-calendar.desktop" "$HOME/.local/share/applications/notion-calendar.desktop"
    ok "Configuraciones de config/ enlazadas en ~/.config"

    # Archivos locales de esta máquina (no versionados)
    if [ ! -f "$DOTFILES/config/hypr/local.conf" ]; then
        cat > "$DOTFILES/config/hypr/local.conf" <<'EOF'
# Ajustes solo de esta máquina (no se versiona; lo creó init.sh).
# Se carga al final de hyprland.conf, así que puede sobrescribir cualquier valor.
# Ejemplos:
# monitor = eDP-1, 1920x1080@60, 0x0, 1
# input {
#     touchpad {
#         natural_scroll = true
#     }
# }
EOF
        ok "Creado config/hypr/local.conf (monitores, touchpad de esta máquina)"
    fi
    if [ ! -f "$DOTFILES/config/hypr/local-lock.conf" ]; then
        cat > "$DOTFILES/config/hypr/local-lock.conf" <<'EOF'
# Ajustes locales de hyprlock para esta máquina (no se versiona; lo creó init.sh).
# Puedes fijar $monitor_panel = <NOMBRE> para restringir el panel lateral a un monitor
# o definir widgets propios para monitores verticales.
EOF
        ok "Creado config/hypr/local-lock.conf (pantalla de bloqueo de esta máquina)"
    fi
    if [ ! -f "$DOTFILES/.env" ]; then
        cp "$DOTFILES/.env.example" "$DOTFILES/.env"
        aviso "Creado .env desde .env.example: completa tus valores"
    fi
    chmod 600 "$DOTFILES/.env"

    find "$DOTFILES" -name '*.sh' -not -path '*/.git/*' -exec chmod +x {} +
    ok "Permisos de ejecución en los scripts"

    # Restos de versiones anteriores de init.sh
    if [ -L "$HOME/.local/share/icons/icons" ]; then
        rm "$HOME/.local/share/icons/icons"
        ok "Quitado el enlace antiguo ~/.local/share/icons/icons"
    fi
    if [ -f "$HOME/.bash_profile" ] && grep -q '^export XCURSOR_PATH=.*~/\.icons' "$HOME/.bash_profile"; then
        sed -i -e '/^export XCURSOR_PATH=.*~\/\.icons/d' -e '/^export XCURSOR_THEME=/d' "$HOME/.bash_profile"
        ok "Quitadas de ~/.bash_profile las variables del cursor (ya las define NixOS)"
    fi

    # Tema: crea tema/tema.conf si falta, genera los tema.* de config/ y el cursor
    if "$DOTFILES/utils/aplicar-tema.sh" > /dev/null; then
        ok "Tema aplicado ($(basename "$(readlink "$DOTFILES/tema/tema.conf")" .conf)); cambiarlo con SUPER + F2"
    else
        aviso "No se pudo aplicar el tema (utils/aplicar-tema.sh)"
    fi

    # Hooks de agentes IA: notificación al terminar cada tarea
    if "$DOTFILES/utils/configurar-ia-hooks.sh" > /dev/null 2>&1; then
        ok "Hooks de notificaciones de IA registrados (Claude Code, Antigravity y Cursor)"
    else
        aviso "No se pudieron registrar los hooks de IA (Node.js o Python 3 requerido)"
    fi

    sincronizar_context_hub
    sincronizar_bugsito "${1:-preguntar}"
}

# Clona o actualiza el repositorio de context-hub y ejecuta su instalador de cliente
sincronizar_context_hub() {
    local ch_dir="$HOME/Proyectos/personal/context-hub"
    if [ ! -d "$ch_dir/.git" ] && [ -d "$HOME/Proyectos/context-hub/.git" ]; then
        ch_dir="$HOME/Proyectos/context-hub"
    elif [ ! -d "$ch_dir/.git" ] && [ -d "$HOME/.local/share/context-hub/.git" ]; then
        ch_dir="$HOME/.local/share/context-hub"
    fi

    if [ -d "$ch_dir/.git" ]; then
        if git -C "$ch_dir" pull --rebase --autostash > /dev/null 2>&1; then
            ok "Context Hub al día (${ch_dir/#$HOME/\~})"
        else
            aviso "No se pudo actualizar context-hub desde GitHub (revisa conexión o git status en ${ch_dir/#$HOME/\~})"
        fi
    else
        mkdir -p "$(dirname "$ch_dir")"
        if git clone -q "$CONTEXT_HUB_REPO" "$ch_dir" 2> /dev/null; then
            ok "Context Hub clonado en ${ch_dir/#$HOME/\~}"
        else
            aviso "No se pudo clonar context-hub ($CONTEXT_HUB_REPO): verifica sesión de GitHub (gh auth login)"
            return 0
        fi
    fi

    if [ -x "$ch_dir/scripts/install-client.sh" ]; then
        if "$ch_dir/scripts/install-client.sh" --non-interactive > /dev/null; then
            ok "Cliente Context Hub instalado (context-init, context-menu y agentes MCP)"
        else
            aviso "No se pudo instalar el modo cliente de context-hub"
        fi
    fi
}

# Inicializa/actualiza el asistente de voz Bugsito (antes Jarvis).
# Prioridad: submódulo en ~/dotfiles/bugsito/ → ~/Proyectos/bugsito → clona en Proyectos.
sincronizar_bugsito() {
    local modo="${1:-preguntar}"

    # 1. Submódulo integrado en dotfiles (ruta canónica)
    local submod_dir="$DOTFILES/bugsito"
    if [ -f "$submod_dir/.git" ] || [ -d "$submod_dir/.git" ]; then
        git -C "$DOTFILES" submodule update --init --remote bugsito > /dev/null 2>&1 || true
        ok "Bugsito al día (submódulo ~/dotfiles/bugsito)"
        bg_dir="$submod_dir"
    else
        # 2. Repo externo (ubicaciones legacy)
        local bg_dir="$HOME/Proyectos/bugsito"
        if [ ! -d "$bg_dir/.git" ] && [ -d "$HOME/Proyectos/personal/bugsito/.git" ]; then
            bg_dir="$HOME/Proyectos/personal/bugsito"
        elif [ ! -d "$bg_dir/.git" ] && [ -d "$HOME/.local/share/bugsito/.git" ]; then
            bg_dir="$HOME/.local/share/bugsito"
        fi

        if [ -d "$bg_dir/.git" ]; then
            if [ "$modo" = "preguntar" ] && [ -t 0 ]; then
                local r=""
                read -rp "  ¿Deseas sincronizar/activar el asistente de voz Bugsito? [S/n] " r
                if [[ "$r" =~ ^[nN] ]]; then
                    ok "Bugsito omitido"
                    return 0
                fi
            fi
            if git -C "$bg_dir" pull --rebase --autostash > /dev/null 2>&1; then
                ok "Bugsito al día (${bg_dir/#$HOME/\~})"
            else
                aviso "No se pudo actualizar bugsito desde GitHub (revisa conexión o git status en ${bg_dir/#$HOME/\~})"
            fi
        else
            if [ "$modo" = "auto" ]; then
                return 0
            fi
            if [ "$modo" = "preguntar" ] && [ -t 0 ]; then
                local r=""
                read -rp "  ¿Deseas instalar el asistente de voz Bugsito en ~/Proyectos/bugsito? [S/n] " r
                if [[ "$r" =~ ^[nN] ]]; then
                    ok "Bugsito omitido (puedes instalarlo con ./init.sh bugsito)"
                    return 0
                fi
            fi
            mkdir -p "$(dirname "$bg_dir")"
            if git clone -q "$BUGSITO_REPO" "$bg_dir" 2> /dev/null; then
                ok "Bugsito clonado en ${bg_dir/#$HOME/\~}"
            else
                aviso "No se pudo clonar bugsito ($BUGSITO_REPO): verifica tu conexión"
                return 0
            fi
        fi
    fi

    if [ -f "$DOTFILES/config/bugsito/config.toml" ]; then
        enlazar "$DOTFILES/config/bugsito/config.toml" "$HOME/.config/bugsito/config.toml"
    fi

    if [ -x "$bg_dir/scripts/install-client.sh" ]; then
        if "$bg_dir/scripts/install-client.sh" --non-interactive > /dev/null; then
            ok "Cliente Bugsito instalado (comandos bugsito/jarvis, tema conectado y motor Genkit)"
        else
            aviso "No se pudo instalar el cliente de Bugsito"
        fi
    fi
}

paso_sistema() {
    titulo "Sistema: NixOS"
    local equipo
    equipo=$(elegir_equipo "${1:-}")
    [[ "$equipo" =~ ^[a-z0-9][a-z0-9-]*$ ]] || error "Equipo inválido o sin elegir: '$equipo'"
    [ -d "$DOTFILES/nixos/equipos/$equipo" ] || nuevo_equipo "$equipo"
    ok "Equipo: $equipo (nixos/equipos/$equipo)"

    local conf_equipo="$DOTFILES/nixos/equipos/$equipo/default.nix"
    resumen_modulos "$conf_equipo"
    if [ -t 0 ] && [ "${MODULOS_YA_CONFIGURADOS:-0}" != "1" ]; then
        local r=""
        read -rp "  ¿Deseas cambiar los módulos antes de continuar? [s/N] " r
        if [[ "$r" =~ ^[sS] ]]; then
            seleccionar_modulos_equipo "$equipo"
            resumen_modulos "$conf_equipo"
        fi
    fi
    pedir_sudo

    # Flakes y nix-command en /etc/nix/nix.conf (máquinas nuevas recién instaladas donde flakes viene desactivado).
    # /etc/nix/nix.conf suele ser un enlace simbólico a /nix/store (de solo lectura), por lo que tee -a falla
    # si no se desenlaza primero.
    if ! grep -qE 'experimental-features.*flakes' /etc/nix/nix.conf 2> /dev/null; then
        como_root mkdir -p /etc/nix
        local conf_nix=""
        [ -f /etc/nix/nix.conf ] && conf_nix=$(cat /etc/nix/nix.conf)
        como_root rm -f /etc/nix/nix.conf
        printf '%s\nexperimental-features = nix-command flakes\n' "$conf_nix" | como_root tee /etc/nix/nix.conf > /dev/null
        como_root systemctl restart nix-daemon.service 2> /dev/null || true
        ok "Habilitadas características experimentales (nix-command flakes) en /etc/nix/nix.conf"
    fi

    local hw=/etc/nixos/hardware-configuration.nix conf=/etc/nixos/configuration.nix

    # 1. Hardware: siempre el de ESTA máquina y fuera del repo. Un enlace al repo
    #    puede apuntar al hardware de otra PC (deja el sistema sin arrancar): se regenera.
    local regenerar=0
    if [ -L "$hw" ]; then
        if [ -f "$hw" ]; then
            como_root cp "$(readlink -f "$hw")" "$hw.respaldo-$FECHA"
        fi
        como_root rm "$hw"
        ok "Quitado el enlace de hardware-configuration.nix al repo"
        regenerar=1
    elif [ ! -f "$hw" ]; then
        regenerar=1
    fi
    if [ "$regenerar" = 1 ]; then
        local generado
        if [ "$SIMULAR" = 1 ]; then
            generado=$(nixos-generate-config --show-hardware-config 2> /dev/null | limpiar_hardware)
        else
            generado=$(sudo nixos-generate-config --show-hardware-config | limpiar_hardware)
        fi
        grep -q 'fileSystems\."/"' <<< "$generado" || error "El hardware generado no tiene la partición raíz (fileSystems.\"/\")"
        printf '%s\n' "$generado" | escribir_root "$hw"
        ok "Generado $hw para esta máquina (sin montajes temporales)"
    else
        local limpio
        limpio=$(limpiar_hardware < "$hw")
        if [ "$limpio" = "$(cat "$hw")" ]; then
            ok "hardware-configuration.nix local de esta máquina (se conserva)"
        else
            grep -q 'fileSystems\."/"' <<< "$limpio" || error "$hw no tiene la partición raíz (fileSystems.\"/\")"
            como_root cp "$hw" "$hw.respaldo-$FECHA"
            printf '%s\n' "$limpio" | escribir_root "$hw"
            ok "Quitados de $hw los montajes temporales (Docker, overlay); respaldo en $hw.respaldo-$FECHA"
        fi
    fi

    # 2. configuration.nix: solo importa el hardware local y el equipo del repo
    local contenido
    contenido="# Generado por $DOTFILES/init.sh: no editar.
# El sistema se define en el repo (equipo \"$equipo\"); el hardware es el archivo local de al lado.
{
  imports = [
    ./hardware-configuration.nix
    $DOTFILES/nixos/equipos/$equipo
  ];
}"
    if [ -f "$conf" ] && [ ! -L "$conf" ] && [ "$(cat "$conf")" = "$contenido" ]; then
        ok "$conf ya apunta al equipo $equipo"
    else
        if [ -L "$conf" ]; then
            como_root rm "$conf"
        elif [ -e "$conf" ]; then
            como_root mv "$conf" "$conf.respaldo-$FECHA"
            ok "Respaldado el configuration.nix anterior en $conf.respaldo-$FECHA"
        fi
        printf '%s\n' "$contenido" | escribir_root "$conf"
        ok "Escrito $conf"
    fi

    # 3. Construir, revisar que arrancará y activar
    if [ "$SIMULAR" = 1 ]; then
        printf '  [simular] nixos-rebuild build + revisar fstab + sudo nixos-rebuild switch\n'
        return
    fi
    local construido
    construido=$(mktemp -d)
    (cd "$construido" && nixos-rebuild build --option experimental-features "nix-command flakes") || error "nixos-rebuild build falló. Los archivos anteriores quedaron en /etc/nixos/*.respaldo-$FECHA"
    if grep -qE ' overlay | fuse|/var/lib/docker' "$construido/result/etc/fstab"; then
        error "El sistema construido monta sistemas de archivos temporales (revisa $hw); no se activa para no dejarlo sin arrancar"
    fi
    local login_antes login_nuevo
    login_antes=$(readlink -f /run/current-system/etc/systemd/system/display-manager.service || true)
    login_nuevo=$(readlink -f "$construido/result/etc/systemd/system/display-manager.service" || true)
    rm -rf "$construido"

    if como_root nixos-rebuild switch --option experimental-features "nix-command flakes"; then
        ok "Sistema actualizado"
    else
        error "nixos-rebuild switch falló. Revisa el error; los archivos anteriores quedaron en /etc/nixos/*.respaldo-$FECHA"
    fi
    if [ -f /etc/dotfiles/android-simulador-sdk ] && [ -x "$DOTFILES/utils/android-simulador.sh" ]; then
        if "$DOTFILES/utils/android-simulador.sh" preparar; then
            ok "Simulador Android (AVD pixel) preparado"
        else
            aviso "No se pudo preparar el simulador Android (android-simulador)"
        fi
    fi
    # NixOS no reinicia el login durante un switch (cerraría la sesión abierta)
    if [ "$login_antes" != "$login_nuevo" ]; then
        aviso "Cambió la pantalla de inicio de sesión: reinicia para verla (hasta entonces, cerrar sesión muestra la anterior)"
    fi
}

paso_apps() {
    titulo "Aplicaciones fuera de nixpkgs"
    if command -v flatpak > /dev/null; then
        flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo \
            || aviso "No se pudo añadir Flathub"
        if flatpak info app.zen_browser.zen > /dev/null 2>&1; then
            ok "Zen Browser ya instalado"
        elif flatpak install -y --noninteractive flathub app.zen_browser.zen; then
            ok "Zen Browser instalado"
        else
            aviso "No se pudo instalar Zen Browser (flatpak install flathub app.zen_browser.zen)"
        fi
    else
        aviso "flatpak no está instalado: primero ./init.sh sistema"
    fi

    local appimage="$HOME/.local/bin/appimages/Thorium.AppImage"
    if [ -f "$appimage" ]; then
        ok "Thorium ya descargado"
    else
        mkdir -p "$(dirname "$appimage")"
        local descargado=0
        if command -v wget > /dev/null; then
            wget -q --show-progress -O "$appimage.tmp" "$THORIUM_URL" && descargado=1 || true
        elif command -v curl > /dev/null; then
            curl -fL --progress-bar -o "$appimage.tmp" "$THORIUM_URL" && descargado=1 || true
        fi
        if [ "$descargado" = 1 ]; then
            mv "$appimage.tmp" "$appimage"
            chmod +x "$appimage"
            ok "Thorium descargado"
        else
            rm -f "$appimage.tmp"
            aviso "No se pudo descargar Thorium (requiere wget o curl)"
        fi
    fi
    [ -f "$appimage" ] && enlazar "$DOTFILES/applications/thorium.desktop" "$HOME/.local/share/applications/thorium.desktop"
    return 0
}

paso_red() {
    titulo "Red: Tailscale"
    if ! command -v tailscale > /dev/null; then
        aviso "tailscale no está instalado: primero ./init.sh sistema"
    elif tailscale status > /dev/null 2>&1; then
        ok "Tailscale ya tiene sesión"
    else
        pedir_sudo
        como_root tailscale up || aviso "No se pudo iniciar sesión en Tailscale (sudo tailscale up)"
    fi
}

paso_actualizar() {
    titulo "Actualizar el repo"
    git -C "$DOTFILES" pull --rebase --autostash || error "git pull falló: resuelve el conflicto y vuelve a ejecutar"
    git -C "$DOTFILES" submodule update --init --remote > /dev/null 2>&1 && ok "Submódulos al día" || true
    ok "Repo al día"
    paso_usuario "auto"
    paso_sistema
}

resumen() {
    titulo "Listo"
    if [ "${#AVISOS[@]}" -gt 0 ]; then
        printf '  Revisar:\n'
        printf '    - %s\n' "${AVISOS[@]}"
    fi
    if [ "$SIMULAR" = 1 ]; then
        printf '  Modo simulación: no se ejecutó nada con sudo.\n'
    fi
}

# =============================================================================

main() {
    local args=()
    for arg in "$@"; do
        case "$arg" in
            --simular) SIMULAR=1 ;;
            -h | --help) ayuda; exit 0 ;;
            *) args+=("$arg") ;;
        esac
    done

    [ "$EUID" -ne 0 ] || error "Ejecuta ./init.sh con tu usuario (pide sudo cuando lo necesita)"
    [ "$DOTFILES" = "$HOME/dotfiles" ] || error "El repo debe estar en ~/dotfiles (las configs usan esa ruta); está en $DOTFILES"

    case "${args[0]:-todo}" in
        todo)         paso_usuario; paso_sistema "${args[1]:-}"; paso_apps; paso_red ;;
        usuario)      paso_usuario ;;
        sistema)      paso_sistema "${args[1]:-}" ;;
        modulos)      local eq; eq=$(elegir_equipo "${args[1]:-}"); seleccionar_modulos_equipo "$eq" ;;
        bugsito|jarvis) titulo "Asistente de voz: Bugsito"; sincronizar_bugsito "forzar" ;;
        apps)         paso_apps ;;
        red)          paso_red ;;
        actualizar)   paso_actualizar ;;
        nuevo-equipo) [ -n "${args[1]:-}" ] || error "Uso: ./init.sh nuevo-equipo <nombre>"
                      nuevo_equipo "${args[1]}" ;;
        *)            ayuda; exit 1 ;;
    esac
    resumen
}

main "$@"
