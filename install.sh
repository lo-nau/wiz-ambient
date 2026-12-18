#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
SYSTEMD_DIR="${HOME}/.config/systemd/user"
PLUGIN_DIR="${HOME}/.config/omarchy/plugins/lo.wiz-ambient"

echo "Installing wiz-ambient CLI & daemon to ${BIN_DIR}/wiz-ambient..."
mkdir -p "${BIN_DIR}"
install -m 755 "${REPO_DIR}/bin/wiz-ambient" "${BIN_DIR}/wiz-ambient"

echo "Installing systemd user service to ${SYSTEMD_DIR}/wiz-ambient.service..."
mkdir -p "${SYSTEMD_DIR}"
install -m 644 "${REPO_DIR}/systemd/wiz-ambient.service" "${SYSTEMD_DIR}/wiz-ambient.service"

echo "Installing Omarchy bar widget plugin to ${PLUGIN_DIR}..."
mkdir -p "${PLUGIN_DIR}/i18n"
install -m 644 "${REPO_DIR}/manifest.json" "${PLUGIN_DIR}/manifest.json"
install -m 644 "${REPO_DIR}/BarWidget.qml" "${PLUGIN_DIR}/BarWidget.qml"
install -m 644 "${REPO_DIR}/i18n/en.json" "${PLUGIN_DIR}/i18n/en.json"

if command -v systemctl >/dev/null 2>&1; then
  systemctl --user daemon-reload
  systemctl --user enable --now wiz-ambient.service
fi

if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin validate "${PLUGIN_DIR}"
  omarchy bar put lo.wiz-ambient --section right
  omarchy restart shell
fi

echo
echo "Done! Next step: run 'wiz-ambient discover' to detect your WiZ devices."
