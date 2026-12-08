#!/bin/bash
# shellcheck disable=SC2034
# Template: copy to config.sh and fill in.
# config.sh is listed in .gitignore and must never be committed.

# Required
SERVER="user@server.example.com"      # or a Host alias from ~/.ssh/config
ADMIN_KEY="$HOME/.ssh/your_admin_key" # only used during setup and uninstall
PROTON="$HOME/Library/CloudStorage/YOUR-PROTON-DRIVE-FOLDER"

# Optional (defaults shown)
# REMOTE_EXPORT="/opt/signudoc/export"     # contracts on the server
# REMOTE_BACKUPS="/opt/signudoc/backups"   # encrypted *.age backups on the server
# ALLOW_FROM=""                            # e.g. "203.0.113.7" or "203.0.113.0/24":
#                                          # pull keys only work from these addresses
# LOCAL_CONTRACTS="$HOME/SignuDoc-Contracts"
# LOCAL_BACKUPS="$HOME/SignuDoc-Backups"
# PROTON_CONTRACTS="SignuDoc-Contracts"    # folder name inside Proton Drive
# PROTON_BACKUPS="SignuDoc-Backups"
# LABEL_PREFIX="com.example"               # use your own reverse domain
# SSH_PQ="prefer"                          # post-quantum key exchange: prefer, require or off
#                                          # (require: refuse connections without it)
