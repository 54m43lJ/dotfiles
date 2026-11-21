#!/bin/bash
# QQ via AUR linuxqq: the official client repackaged; updates ride the AUR
# helper.
# Selected by the qq module (AUR vs AppImage) — or install directly.

install_module() {
    log "Installing QQ (AUR linuxqq)..."
    yay_ins linuxqq
    log "QQ configured."
}
