#!/usr/bin/env bash
# Prepara el AVD "pixel" (API 35, Google APIs, x86_64) y puede abrirlo.
# El emulador y la imagen viven en el SDK de Nix (ANDROID_SIMULADOR_SDK o
# /etc/dotfiles/android-simulador-sdk). Se enlazan dentro de ~/Android/Sdk
# para que `flutter emulators` los encuentre. El binario que baja sdkmanager
# no arranca en NixOS.
#
#   utils/android-simulador.sh preparar   # enlaces y AVD, sin ventana
#   utils/android-simulador.sh lanzar     # preparar y abrir el simulador
set -euo pipefail

NOMBRE_AVD="pixel"
API="35"
TIPO="google_apis"
ABI="x86_64"
PAQUETE="system-images;android-${API};${TIPO};${ABI}"
SDK_USUARIO="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME}/Android/Sdk}}"
MODO="${1:-lanzar}"

if [[ -z "${ANDROID_SIMULADOR_SDK:-}" && -f /etc/dotfiles/android-simulador-sdk ]]; then
  ANDROID_SIMULADOR_SDK="$(tr -d '[:space:]' < /etc/dotfiles/android-simulador-sdk)"
fi

usage() {
  echo "Uso: android-simulador.sh [preparar|lanzar]"
}

enlazar() {
  local origen="$1" destino="$2"
  if [[ -e "$destino" && ! -L "$destino" ]]; then
    mv "$destino" "${destino}.respaldo-$(date +%Y%m%d%H%M%S)"
  fi
  mkdir -p "$(dirname "$destino")"
  ln -sfn "$origen" "$destino"
}

exigir_sdk() {
  if [[ -z "${ANDROID_SIMULADOR_SDK:-}" ]]; then
    echo "El simulador Android todavía no está en este sistema."
    echo "Aplícalo con nix-switch y vuelve a ejecutar android-simulador."
    return 1
  fi
  if [[ ! -e "${ANDROID_SIMULADOR_SDK}/emulator/emulator" ]]; then
    echo "El SDK de Nix no trae emulador: ${ANDROID_SIMULADOR_SDK}" >&2
    return 1
  fi
  if [[ ! -d "${ANDROID_SIMULADOR_SDK}/system-images/android-${API}/${TIPO}/${ABI}" ]]; then
    echo "El SDK de Nix no trae la imagen ${PAQUETE}" >&2
    return 1
  fi
}

avdmanager_bin() {
  local candidato
  if [[ -x "${ANDROID_SIMULADOR_SDK}/cmdline-tools/latest/bin/avdmanager" ]]; then
    printf '%s\n' "${ANDROID_SIMULADOR_SDK}/cmdline-tools/latest/bin/avdmanager"
    return
  fi
  candidato="$(find "${ANDROID_SIMULADOR_SDK}/cmdline-tools" -path '*/bin/avdmanager' -type f -print -quit 2>/dev/null || true)"
  if [[ -z "$candidato" ]]; then
    echo "No está avdmanager en el SDK de Nix." >&2
    return 1
  fi
  printf '%s\n' "$candidato"
}

poner_config() {
  local archivo="$1" clave="$2" valor="$3"
  if grep -q "^${clave}=" "$archivo"; then
    sed -i "s|^${clave}=.*|${clave}=${valor}|" "$archivo"
  else
    printf '%s=%s\n' "$clave" "$valor" >> "$archivo"
  fi
}

ya_preparado() {
  [[ -e "${SDK_USUARIO}/emulator/emulator" ]] \
    && [[ -d "${SDK_USUARIO}/system-images/android-${API}/${TIPO}/${ABI}" ]] \
    && [[ -f "${HOME}/.android/avd/${NOMBRE_AVD}.ini" ]]
}

preparar() {
  local codigo=0 avd imagen config gestor
  if [[ -z "${ANDROID_SIMULADOR_SDK:-}" ]]; then
    if ya_preparado; then
      echo "AVD ${NOMBRE_AVD} listo en ${SDK_USUARIO}"
      return 0
    fi
    echo "El simulador Android todavía no está en este sistema."
    echo "Aplícalo con nix-switch y vuelve a ejecutar android-simulador."
    return 1
  fi
  exigir_sdk || codigo=$?
  if [[ "$codigo" -ne 0 ]]; then
    return "$codigo"
  fi

  enlazar "${ANDROID_SIMULADOR_SDK}/emulator" "${SDK_USUARIO}/emulator"
  mkdir -p "${SDK_USUARIO}/system-images/android-${API}/${TIPO}"
  enlazar \
    "${ANDROID_SIMULADOR_SDK}/system-images/android-${API}/${TIPO}/${ABI}" \
    "${SDK_USUARIO}/system-images/android-${API}/${TIPO}/${ABI}"

  avd="${HOME}/.android/avd/${NOMBRE_AVD}.ini"
  imagen="${SDK_USUARIO}/system-images/android-${API}/${TIPO}/${ABI}"
  if [[ ! -f "$avd" ]]; then
    echo "Creando el AVD ${NOMBRE_AVD} (${PAQUETE})…"
    gestor="$(avdmanager_bin)"
    if ! ANDROID_SDK_ROOT="$ANDROID_SIMULADOR_SDK" \
      ANDROID_HOME="$ANDROID_SIMULADOR_SDK" \
      printf 'no\n' | "$gestor" create avd \
        --force \
        --name "$NOMBRE_AVD" \
        --package "$PAQUETE" \
        --device "pixel_6"
    then
      ANDROID_SDK_ROOT="$ANDROID_SIMULADOR_SDK" \
        ANDROID_HOME="$ANDROID_SIMULADOR_SDK" \
        printf 'no\n' | "$gestor" create avd \
          --force \
          --name "$NOMBRE_AVD" \
          --package "$PAQUETE"
    fi
  fi

  config="${HOME}/.android/avd/${NOMBRE_AVD}.avd/config.ini"
  if [[ ! -f "$config" ]]; then
    echo "avdmanager no dejó ${config}" >&2
    return 1
  fi
  poner_config "$config" "hw.keyboard" "yes"
  poner_config "$config" "hw.ramSize" "2048"
  poner_config "$config" "hw.gpu.enabled" "yes"
  poner_config "$config" "hw.gpu.mode" "host"
  poner_config "$config" "image.sysdir.1" "system-images/android-${API}/${TIPO}/${ABI}/"
  if [[ ! -e "${imagen}/system.img" && ! -e "${imagen}/system.img.qcow2" ]]; then
    echo "La imagen enlazada no tiene system.img: ${imagen}" >&2
    return 1
  fi
  echo "AVD ${NOMBRE_AVD} listo en ${SDK_USUARIO}"
}

lanzar() {
  local emu
  preparar
  emu="${SDK_USUARIO}/emulator/emulator"
  if pgrep -f "qemu-system-.*-avd ${NOMBRE_AVD}" >/dev/null 2>&1; then
    echo "El simulador ${NOMBRE_AVD} ya está encendido."
    notify-send "Simulador Android" "El AVD ${NOMBRE_AVD} ya está encendido" 2>/dev/null || true
    return 0
  fi
  echo "Abriendo el simulador ${NOMBRE_AVD}…"
  ANDROID_SDK_ROOT="$SDK_USUARIO" \
    ANDROID_HOME="$SDK_USUARIO" \
    ANDROID_AVD_HOME="${HOME}/.android/avd" \
    QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-xcb}" \
    nohup "$emu" -avd "$NOMBRE_AVD" -netdelay none -netspeed full \
      >"${XDG_RUNTIME_DIR:-/tmp}/android-simulador.log" 2>&1 &
  disown || true
  notify-send "Simulador Android" "Abriendo el AVD ${NOMBRE_AVD}" 2>/dev/null || true
}

case "$MODO" in
  preparar) preparar ;;
  lanzar) lanzar ;;
  -h|--help) usage ;;
  *)
    echo "Modo desconocido: $MODO"
    usage
    exit 1
    ;;
esac
