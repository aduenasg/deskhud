#!/bin/bash
# Double-click to install DeskHUD (opens Terminal and runs the installer).
# Doble clic para instalar DeskHUD (abre la Terminal y lanza el instalador).
cd "$(dirname "$0")" && ./install.sh
echo; read -r -p "Press Enter to close this window · Pulsa Intro para cerrar esta ventana…" _
