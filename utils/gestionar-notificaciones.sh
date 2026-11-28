#!/usr/bin/env bash
# Gestiona qué categorías de notificaciones están activas (SUPER + F4).
# Abre un menú Rofi con checkboxes; el cambio se aplica al instante en Mako.
#
# --solo-reglas  Solo escribe las reglas en la config de Mako sin abrir Rofi.
#                Llamado por utils/aplicar-tema.sh tras regenerar la config.
#
# Categorías:
#   ia       → notificaciones de Claude Code, Agy, Cursor y Hermes (app-name=ia)
#   celular  → notificaciones recibidas del móvil por Valent (app-name=Valent)
#   sistema  → todas las demás apps (usa mode=ocultas internamente)
#
# Estado persistente en: ~/.config/mako/notif-estado.state

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -f "$HOME/dotfiles/.env" ] && source "$HOME/dotfiles/.env"
ESTADO="$HOME/.config/mako/notif-estado.state"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/mako/config"
MARCA_INI="# FILTROS-NOTIF:INI"
MARCA_FIN="# FILTROS-NOTIF:FIN"

# ------------------------------------------------------------------
# Helpers de estado
# ------------------------------------------------------------------
init_estado() {
    mkdir -p "$(dirname "$ESTADO")"
    [ -f "$ESTADO" ] || printf 'ia=1\ncelular=1\nsistema=1\n' > "$ESTADO"
    grep -q "^celular=" "$ESTADO" || echo "celular=1" >> "$ESTADO"
}

get_val() {
    grep "^${1}=" "$ESTADO" 2>/dev/null | cut -d= -f2 || echo 1
}

set_val() {
    local k="$1" v="$2"
    if grep -q "^${k}=" "$ESTADO" 2>/dev/null; then
        sed -i "s|^${k}=.*|${k}=${v}|" "$ESTADO"
    else
        echo "${k}=${v}" >> "$ESTADO"
    fi
}

toggle_val() {
    local actual
    actual=$(get_val "$1")
    [ "$actual" = "1" ] && set_val "$1" 0 || set_val "$1" 1
}

# ------------------------------------------------------------------
# Helpers para reenvío de PC hacia celular con Valent
# ------------------------------------------------------------------
_obtener_schema_valent() {
    local bin prefix root
    bin=$(which valent 2>/dev/null || true)
    [ -n "$bin" ] || return 1
    prefix=$(dirname "$(dirname "$(readlink -f "$bin")")")
    root=$(find "$prefix/share/gsettings-schemas" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | head -n1)
    [ -n "$root" ] && echo "$root"
}

get_valent_reenvio() {
    [ -n "${VALENT_DEVICE_ID:-}" ] || { echo "0"; return; }
    local schema_root val
    schema_root=$(_obtener_schema_valent)
    [ -n "$schema_root" ] || { echo "0"; return; }
    val=$(XDG_DATA_DIRS="$schema_root:$XDG_DATA_DIRS" \
          gsettings get "ca.andyholmes.Valent.Plugin.notification:/ca/andyholmes/valent/device/$VALENT_DEVICE_ID/plugin/notification/" forward-when-active 2>/dev/null || echo "false")
    [ "$val" = "true" ] && echo "1" || echo "0"
}

toggle_valent_reenvio() {
    [ -n "${VALENT_DEVICE_ID:-}" ] || return 0
    local schema_root actual nuevo
    schema_root=$(_obtener_schema_valent)
    [ -n "$schema_root" ] || return 0
    actual=$(get_valent_reenvio)
    [ "$actual" = "1" ] && nuevo="false" || nuevo="true"
    XDG_DATA_DIRS="$schema_root:$XDG_DATA_DIRS" \
        gsettings set "ca.andyholmes.Valent.Plugin.notification:/ca/andyholmes/valent/device/$VALENT_DEVICE_ID/plugin/notification/" forward-notifications true 2>/dev/null || true
    XDG_DATA_DIRS="$schema_root:$XDG_DATA_DIRS" \
        gsettings set "ca.andyholmes.Valent.Plugin.notification:/ca/andyholmes/valent/device/$VALENT_DEVICE_ID/plugin/notification/" forward-when-active "$nuevo" 2>/dev/null || true
}

# ------------------------------------------------------------------
# Reglas dinámicas en la config de Mako
# ------------------------------------------------------------------
escribir_reglas() {
    [ ! -f "$CONFIG" ] && return 0

    # Eliminar sección dinámica previa
    sed -i "/^${MARCA_INI}$/,/^${MARCA_FIN}$/d" "$CONFIG"

    local ia celular sistema
    ia=$(get_val ia)
    celular=$(get_val celular)
    sistema=$(get_val sistema)

    {
        echo ""
        echo "$MARCA_INI"

        # Cuando sistema está oculto (mode=ocultas), permitir las categorías activas
        if [ "$ia" = "1" ]; then
            printf '[mode=ocultas app-name=ia]\ninvisible=0\n\n'
        fi
        if [ "$celular" = "1" ]; then
            printf '[mode=ocultas app-name=Valent]\ninvisible=0\n\n'
            printf '[mode=ocultas desktop-entry=ca.andyholmes.Valent]\ninvisible=0\n\n'
        fi

        # Cuando una categoría está desmarcada, bloquearla siempre (incluso en modo normal)
        if [ "$ia" = "0" ]; then
            printf '[app-name=ia]\ninvisible=1\n\n'
        fi
        if [ "$celular" = "0" ]; then
            printf '[app-name=Valent]\ninvisible=1\n\n'
            printf '[desktop-entry=ca.andyholmes.Valent]\ninvisible=1\n\n'
        fi

        echo "$MARCA_FIN"
    } >> "$CONFIG"
}

aplicar_modo_ocultas() {
    command -v makoctl >/dev/null 2>&1 || return 0
    makoctl mode >/dev/null 2>&1 || return 0

    local sistema
    sistema=$(get_val sistema)
    local modos_activos
    modos_activos=$(makoctl mode 2>/dev/null | tr '\n' ' ')

    if [ "$sistema" = "0" ]; then
        echo "$modos_activos" | grep -qw ocultas \
            || makoctl mode -a ocultas >/dev/null 2>&1 || true
    else
        echo "$modos_activos" | grep -qw ocultas \
            && makoctl mode -r ocultas >/dev/null 2>&1 || true
    fi
}

aplicar_todo() {
    escribir_reglas
    makoctl reload 2>/dev/null || true
    aplicar_modo_ocultas
}

# ------------------------------------------------------------------
# Modo --solo-reglas (sin Rofi, para aplicar-tema.sh)
# ------------------------------------------------------------------
if [ "${1:-}" = "--solo-reglas" ]; then
    init_estado
    escribir_reglas
    exit 0
fi

# ------------------------------------------------------------------
# Verificaciones previas al menú
# ------------------------------------------------------------------
if ! command -v makoctl >/dev/null 2>&1; then
    notify-send -u critical "Notificaciones" "Mako no disponible" 2>/dev/null || true
    exit 1
fi
if ! makoctl mode >/dev/null 2>&1; then
    notify-send -u critical "Notificaciones" "Mako no está en marcha" 2>/dev/null || true
    exit 1
fi
if [ ! -f "$CONFIG" ]; then
    notify-send -u critical "Notificaciones" "Falta config de Mako. Ejecuta tema-aplicar." 2>/dev/null || true
    exit 1
fi

init_estado

# Asegurar que las reglas base del modo=ocultas están en el config
if ! grep -q '^\[mode=ocultas\]$' "$CONFIG"; then
    cat >> "$CONFIG" <<'EOF'

[mode=ocultas]
invisible=1

[mode=ocultas app-name=Notificaciones]
invisible=0
EOF
    makoctl reload >/dev/null 2>&1 || true
fi

# ------------------------------------------------------------------
# Selector de voz neuronal (Piper TTS)
# ------------------------------------------------------------------
CONFIG_VOZ="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/voz.conf"
NEST_CONF="/etc/dotfiles/nest.conf"

poner_clave_voz() {
    local k="$1" v="$2"
    mkdir -p "$(dirname "$CONFIG_VOZ")"
    touch "$CONFIG_VOZ"
    if grep -q "^${k}=" "$CONFIG_VOZ" 2>/dev/null; then
        sed -i "s|^${k}=.*|${k}=${v}|" "$CONFIG_VOZ"
    else
        printf '%s=%s\n' "$k" "$v" >> "$CONFIG_VOZ"
    fi
}

clave_voz() {
    local valor
    valor=$(grep "^${1}=" "$CONFIG_VOZ" 2>/dev/null | tail -n1 | cut -d= -f2-) || true
    printf '%s' "$valor"
}

nest_configurado() {
    local nombre
    [ -f "$NEST_CONF" ] || return 1
    nombre=$(grep '^dispositivo=' "$NEST_CONF" 2>/dev/null | tail -n1 | cut -d= -f2-) || true
    [ -n "$nombre" ]
}

# Ausente y con Nest configurado = activo, igual que utils/voz.sh.
valor_nest() {
    local valor
    valor=$(clave_voz "nest_$1")
    if [ -z "$valor" ]; then
        echo 1
    else
        echo "$valor"
    fi
}

toggle_nest() {
    local actual
    actual=$(valor_nest "$1")
    if [ "$actual" = "1" ]; then
        poner_clave_voz "nest_$1" 0
    else
        poner_clave_voz "nest_$1" 1
    fi
}

icono_nest() { [ "$(valor_nest "$1")" = "1" ] && echo "✓" || echo "✗"; }

elegir_voz() {
    local piper_dir="${XDG_DATA_HOME:-$HOME/.local/share}/piper"

    local opciones=(
        "Claude (Latino neutro — Femenina natural)"
        "Ald (Latino — Masculina)"
        "Sharvard (España — Femenina natural)"
        "Dave (España — Masculina)"
        "Espeak (Robótica sintética)"
    )

    local sel
    sel=$(printf '%s\n' "${opciones[@]}" \
        | rofi -dmenu -i -p "Elegir voz" -format i \
            -theme-str 'window { width: 500px; }' 2>/dev/null) || return 0

    case "$sel" in
        0) poner_clave_voz modelo "$piper_dir/es_MX-claude-high.onnx" ;;
        1) poner_clave_voz modelo "$piper_dir/es_MX-ald-medium.onnx" ;;
        2) poner_clave_voz modelo "$piper_dir/es_ES-sharvard-medium.onnx" ;;
        3) poner_clave_voz modelo "$piper_dir/es_ES-davefx-medium.onnx" ;;
        4) poner_clave_voz modelo "" ;;
    esac

    "$SCRIPT_DIR/voz.sh" --silencio "Voz seleccionada correctamente" 2>/dev/null &
}

# ------------------------------------------------------------------
# Menú Rofi interactivo (loop hasta Escape)
# ------------------------------------------------------------------
icono() { [ "$(get_val "$1")" = "1" ] && echo "✓" || echo "✗"; }
icono_reenvio() { [ "$(get_valent_reenvio)" = "1" ] && echo "✓" || echo "✗"; }

while true; do
    ids=()
    etiquetas=()
    agregar() { ids+=("$1"); etiquetas+=("$2"); }

    agregar ia "$(icono ia)  IA — Claude Code · Agy · Cursor · Hermes"
    agregar celular "$(icono celular)  Celular (Valent) — avisos del móvil en pantalla"
    agregar sistema "$(icono sistema)  Sistema — todas las demás apps"
    agregar sep "───────────────────────────────────"

    [ -f "$HOME/dotfiles/.env" ] && source "$HOME/dotfiles/.env"
    if [ -n "${VALENT_DEVICE_ID:-}" ]; then
        agregar reenvio "$(icono_reenvio)  Reenviar avisos de PC al celular (Valent activo)"
    else
        agregar reenvio "  Reenviar al celular (falta VALENT_DEVICE_ID en .env)"
    fi

    if nest_configurado; then
        agregar nest_bugsito "$(icono_nest bugsito)  Bugsito responde por el Nest"
        agregar nest_notif "$(icono_nest notif)  Notificaciones habladas por el Nest"
    fi

    agregar sep2 "───────────────────────────────────"
    agregar voz "  Cambiar voz TTS (Piper neuronal)"
    agregar sep3 "───────────────────────────────────"
    agregar mostrar "  Mostrar todo"
    agregar ocultar "  Ocultar todo"

    indice=$(printf '%s\n' "${etiquetas[@]}" \
        | rofi -dmenu -i -p "Notificaciones" -no-custom -format i \
            -theme-str 'window { width: 620px; }' 2>/dev/null) || break

    case "${ids[$indice]:-}" in
        ia) toggle_val ia; aplicar_todo ;;
        celular) toggle_val celular; aplicar_todo ;;
        sistema) toggle_val sistema; aplicar_todo ;;
        reenvio) toggle_valent_reenvio ;;
        nest_bugsito) toggle_nest bugsito ;;
        nest_notif) toggle_nest notif ;;
        voz) elegir_voz ;;
        mostrar) set_val ia 1; set_val celular 1; set_val sistema 1; aplicar_todo ;;
        ocultar) set_val ia 0; set_val celular 0; set_val sistema 0; aplicar_todo ;;
        sep|sep2|sep3) continue ;;
        *) break ;;
    esac
done

# Notificación de estado al cerrar
ia=$(get_val ia); celular=$(get_val celular); sistema=$(get_val sistema)
if [ "$ia" = "1" ] && [ "$celular" = "1" ] && [ "$sistema" = "1" ]; then
    MSG="Todo visible"
elif [ "$ia" = "0" ] && [ "$celular" = "0" ] && [ "$sistema" = "0" ]; then
    MSG="Todo oculto"
else
    activos=()
    [ "$ia" = "1" ] && activos+=("IA")
    [ "$celular" = "1" ] && activos+=("Celular")
    [ "$sistema" = "1" ] && activos+=("Sistema")
    if [ ${#activos[@]} -eq 0 ]; then
        MSG="Todo oculto"
    else
        IFS=', '
        MSG="Visibles: ${activos[*]}"
    fi
fi
notify-send -a Notificaciones -t 4000 "Notificaciones" "$MSG" 2>/dev/null || true
