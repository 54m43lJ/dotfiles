#!/bin/bash
# QQ installer: pick AUR (linuxqq) or official AppImage.

install_module() {
    local method
    select_one method "qq/aur" "qq/appimage" \
        || { warn "QQ install skipped."; return 0; }
    install_modules "$method"
}
