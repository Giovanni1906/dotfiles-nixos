#!/usr/bin/env bash
# Módulo de voz reutilizable: pitido y/o texto en español.
# Uso:
#   voz.sh "texto"            → pitido + habla el texto
#   voz.sh --sonido           → solo pitido (complete.oga)
#   voz.sh --alerta           → solo pitido de alerta (dialog-warning.oga)
#   voz.sh --silencio "texto" → solo habla, sin pitido
#
# Motor TTS principal: Piper TTS (red neuronal local, voz natural).
# Modelos en: ~/.local/share/piper/
# Configuración opcional en: ~/.config/dotfiles/voz.conf (modelo=..., nest_bugsito=, nest_notif=)
# Respaldo: espeak-ng (si piper o el modelo no están disponibles).
#
#   voz.sh --bugsito "texto"       → frase de Bugsito (Nest si está libre y activo)
#   voz.sh --notificacion "texto"  → aviso hablado (Nest si está libre y activo)
#
# El Nest no recibe el audio del PC. Bugsito solo habla si el Nest está libre.
# Una notificación baja un poco el volumen, suelta el aviso y devuelve el volumen,
# aunque haya música. Si el Nest no acepta el aviso, sale por el parlante local.

SONIDOS="/run/current-system/sw/share/sounds/freedesktop/stereo"
CONFIG_VOZ="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/voz.conf"
NEST_CONF="${NEST_CONF:-/etc/dotfiles/nest.conf}"
NEST_PUERTO=8910

_pitido() {
    local archivo="${1:-$SONIDOS/complete.oga}"
    paplay "$archivo" 2>/dev/null \
        || paplay "$SONIDOS/message-new-instant.oga" 2>/dev/null \
        || true
}

_buscar_piper() {
    if command -v piper >/dev/null 2>&1; then
        command -v piper
        return 0
    fi
    find /nix/store -maxdepth 3 -name piper -type f -executable 2>/dev/null | head -n1
}

_asegurar_modelo_piper() {
    local piper_dir="${XDG_DATA_HOME:-$HOME/.local/share}/piper"
    local modelo_defecto="$piper_dir/es_MX-claude-high.onnx"
    local json_defecto="$piper_dir/es_MX-claude-high.onnx.json"
    local base_url="https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/es/es_MX/claude/high"

    if [ ! -f "$modelo_defecto" ] || [ ! -f "$json_defecto" ]; then
        if command -v curl >/dev/null 2>&1; then
            mkdir -p "$piper_dir"
            curl -sSL -o "$modelo_defecto.tmp" "$base_url/es_MX-claude-high.onnx" \
                && mv "$modelo_defecto.tmp" "$modelo_defecto" 2>/dev/null || rm -f "$modelo_defecto.tmp"
            curl -sSL -o "$json_defecto.tmp" "$base_url/es_MX-claude-high.onnx.json" \
                && mv "$json_defecto.tmp" "$json_defecto" 2>/dev/null || rm -f "$json_defecto.tmp"
        fi
    fi
}

_clave_conf() {
    local archivo="$1" clave="$2" valor
    [ -f "$archivo" ] || return 0
    valor=$(grep "^${clave}=" "$archivo" 2>/dev/null | tail -n1 | cut -d= -f2-) || true
    printf '%s' "$valor"
}

_modelo_piper() {
    local piper_dir="${XDG_DATA_HOME:-$HOME/.local/share}/piper"
    local modelo custom candidato
    custom=$(_clave_conf "$CONFIG_VOZ" modelo)
    if [ -n "$custom" ] && [ -f "$custom" ]; then
        printf '%s' "$custom"
        return 0
    fi
    _asegurar_modelo_piper
    for candidato in \
        "$piper_dir/es_MX-claude-high.onnx" \
        "$piper_dir/es_ES-sharvard-medium.onnx" \
        "$piper_dir/es_MX-ald-medium.onnx" \
        "$piper_dir/es_ES-davefx-medium.onnx"; do
        if [ -f "$candidato" ]; then
            printf '%s' "$candidato"
            return 0
        fi
    done
    return 1
}

# 0 si esta frase debe intentar el Nest. El valor ausente, con el Nest configurado, queda activo.
_nest_corresponde() {
    local origen="$1" dispositivo quiere
    [ "$origen" = "bugsito" ] || [ "$origen" = "notif" ] || return 1
    command -v catt >/dev/null 2>&1 || return 1
    dispositivo=$(_clave_conf "$NEST_CONF" dispositivo)
    [ -n "$dispositivo" ] || return 1
    quiere=$(_clave_conf "$CONFIG_VOZ" "nest_${origen}")
    [ -z "$quiere" ] || [ "$quiere" = "1" ]
}

# Imprime "ESTADO VOLUMEN". VOLUMEN es un entero 0-100 o vacío.
_nest_estado() {
    catt -d "$1" info -j 2>/dev/null | python3 -c '
import json, sys
try:
    datos = json.load(sys.stdin)
except Exception:
    sys.exit(1)
estado = datos.get("player_state") or "UNKNOWN"
vol = datos.get("volume_level")
pct = "" if vol is None else str(int(round(float(vol) * 100)))
print(estado + " " + pct)
'
}

_nest_libre() {
    case "$1" in
        IDLE|UNKNOWN) return 0 ;;
        *) return 1 ;;
    esac
}

_ip_local_hacia() {
    local destino="$1"
    ip -4 route get "$destino" 2>/dev/null | sed -n 's/.* src \([^ ]*\).*/\1/p' | head -n1
}

_sintetizar_wav() {
    local texto="$1" destino="$2" piper_bin modelo
    piper_bin=$(_buscar_piper || true)
    modelo=$(_modelo_piper || true)
    if [ -n "$piper_bin" ] && [ -n "$modelo" ]; then
        printf '%s\n' "$texto" | "$piper_bin" --model "$modelo" --output-file "$destino" >/dev/null 2>&1 \
            && [ -s "$destino" ] && return 0
    fi
    command -v espeak-ng >/dev/null 2>&1 \
        && espeak-ng -v es-419 -s 145 -a 90 -w "$destino" -- "$texto" >/dev/null 2>&1 \
        && [ -s "$destino" ]
}

# 0 si el Nest reprodujo la frase. 1 para que el llamador use el parlante local.
# El segundo argumento "forzar" entrega el aviso aunque haya música: baja 15 puntos
# el volumen, habla y lo devuelve. Cast no puede mezclar la voz encima de otra app.
_hablar_por_nest() {
    local texto="$1" forzar="${2:-}"
    local dispositivo ip_nest ip_local dir wav mp3 servidor intento
    local info estado volumen nuevo volumen_previo="" estado_previo=""
    dispositivo=$(_clave_conf "$NEST_CONF" dispositivo)
    info=$(_nest_estado "$dispositivo" || true)
    estado=${info%% *}
    volumen=${info#* }
    [ "$estado" = "$volumen" ] && volumen=""
    if ! _nest_libre "$estado" && [ "$forzar" != "forzar" ]; then
        return 1
    fi

    dir=$(mktemp -d /tmp/voz-nest.XXXXXX)
    wav="$dir/frase.wav"
    mp3="$dir/frase.mp3"
    if ! _sintetizar_wav "$texto" "$wav" \
        || ! ffmpeg -y -loglevel error -i "$wav" -codec:a libmp3lame -qscale:a 5 "$mp3" >/dev/null 2>&1; then
        rm -rf "$dir"
        return 1
    fi

    ip_nest=$(catt scan -j 2>/dev/null | python3 -c '
import json, sys
nombre = sys.argv[1].lower()
try:
    datos = json.load(sys.stdin)
except Exception:
    sys.exit(1)
for titulo, info in datos.items():
    if titulo.lower() == nombre:
        print(info.get("host") or "")
        break
' "$dispositivo") || true
    ip_local=$(_ip_local_hacia "$ip_nest")
    if [ -z "$ip_nest" ] || [ -z "$ip_local" ]; then
        rm -rf "$dir"
        return 1
    fi

    exec 9>/tmp/voz-nest.lock
    if ! flock -n 9; then
        rm -rf "$dir"
        return 1
    fi

    if [ "$forzar" = "forzar" ] && ! _nest_libre "$estado" && [ -n "$volumen" ]; then
        nuevo=$(( volumen - 15 ))
        [ "$nuevo" -lt 15 ] && nuevo=15
        if [ "$nuevo" -lt "$volumen" ]; then
            catt -d "$dispositivo" volume "$nuevo" >/dev/null 2>&1 || true
            volumen_previo=$volumen
        fi
        estado_previo=$(mktemp /tmp/voz-nest-estado.XXXXXX)
        catt -d "$dispositivo" save "$estado_previo" >/dev/null 2>&1 || rm -f "$estado_previo"
    fi

    python3 -m http.server "$NEST_PUERTO" --bind "$ip_local" --directory "$dir" >/dev/null 2>&1 &
    servidor=$!
    for intento in 1 2 3 4 5 6 7 8 9 10; do
        if bash -c "echo >/dev/tcp/${ip_local}/${NEST_PUERTO}" 2>/dev/null; then
            break
        fi
        sleep 0.1
    done

    if timeout 90 catt -d "$dispositivo" cast --block "http://${ip_local}:${NEST_PUERTO}/frase.mp3" >/dev/null 2>&1; then
        kill "$servidor" 2>/dev/null || true
        wait "$servidor" 2>/dev/null || true
        if [ -n "$estado_previo" ] && [ -s "$estado_previo" ]; then
            catt -d "$dispositivo" restore "$estado_previo" >/dev/null 2>&1 || true
        fi
        if [ -n "$volumen_previo" ]; then
            catt -d "$dispositivo" volume "$volumen_previo" >/dev/null 2>&1 || true
        fi
        rm -f "$estado_previo"
        rm -rf "$dir"
        return 0
    fi

    kill "$servidor" 2>/dev/null || true
    wait "$servidor" 2>/dev/null || true
    if [ -n "$volumen_previo" ]; then
        catt -d "$dispositivo" volume "$volumen_previo" >/dev/null 2>&1 || true
    fi
    rm -f "$estado_previo"
    rm -rf "$dir"
    return 1
}

_hablar_local() {
    local texto="${1:-}"
    [ -z "$texto" ] && return 0

    local piper_bin modelo
    piper_bin=$(_buscar_piper || true)
    modelo=$(_modelo_piper || true)

    if [ -n "$piper_bin" ] && [ -n "$modelo" ] && command -v paplay >/dev/null 2>&1; then
        echo "$texto" | "$piper_bin" --model "$modelo" --output-raw 2>/dev/null \
            | paplay --raw --rate=22050 --channels=1 --format=s16le 2>/dev/null \
            && return 0
    fi

    command -v espeak-ng >/dev/null 2>&1 \
        && espeak-ng -v es-419 -s 145 -a 90 -- "$texto" 2>/dev/null \
        || true
}

_hablar() {
    local texto="${1:-}" origen="${2:-}"
    [ -z "$texto" ] && return 0
    if _nest_corresponde "$origen"; then
        if [ "$origen" = "notif" ]; then
            _hablar_por_nest "$texto" forzar && return 0
        elif _hablar_por_nest "$texto"; then
            return 0
        fi
    fi
    _hablar_local "$texto"
}

case "${1:-}" in
    --sonido)
        _pitido
        ;;
    --alerta)
        _pitido "$SONIDOS/dialog-warning.oga"
        ;;
    --silencio)
        _hablar "${2:-}"
        ;;
    --bugsito)
        _hablar "${2:-}" bugsito
        ;;
    --notificacion)
        _hablar "${2:-}" notif
        ;;
    "")
        _pitido
        ;;
    *)
        _pitido
        sleep 0.4
        _hablar "$1"
        ;;
esac
