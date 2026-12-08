#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
#
# Post-quantum key exchange for every ssh connection of signudoc-pull.
# Sourced by setup-pull.sh, uninstall.sh and the installed pull scripts.
#
# A hybrid key exchange (ML-KEM or Streamlined NTRU Prime, each combined
# with X25519) protects recorded traffic against later decryption by a
# quantum computer. Login keys stay Ed25519: OpenSSH has no post-quantum
# signatures yet.
#
# SSH_PQ (in config.sh):
#   prefer   (default) use post-quantum if this ssh supports it, else classical
#   require  refuse to connect without post-quantum key exchange
#   off      leave the ssh defaults alone

# Hybrid algorithms, best first. Only names this ssh knows are used,
# because ssh refuses to start with an unknown algorithm name.
SSH_PQ_ALGS="mlkem768x25519-sha256 sntrup761x25519-sha512@openssh.com"

# Prints the post-quantum algorithms this ssh supports, comma-separated.
ssh_pq_available() {
  local have list="" a
  have=" $(ssh -Q kex 2>/dev/null | tr '\n' ' ') "
  for a in $SSH_PQ_ALGS; do
    case "$have" in *" $a "*) list="$list${list:+,}$a" ;; esac
  done
  echo "$list"
}

# Prints the ssh option for SSH_PQ, or nothing. Fails for "require"
# without post-quantum support and for invalid values.
ssh_pq_opt() {
  local list
  case "${SSH_PQ:-prefer}" in
    off) return 0 ;;
    prefer | require) ;;
    *)
      echo "SSH_PQ must be prefer, require or off." >&2
      return 2
      ;;
  esac
  list="$(ssh_pq_available)"
  if [ -z "$list" ]; then
    if [ "${SSH_PQ:-prefer}" = require ]; then
      echo "This ssh has no post-quantum key exchange, but SSH_PQ=require." >&2
      return 1
    fi
    return 0
  fi
  if [ "${SSH_PQ:-prefer}" = require ]; then
    echo "-oKexAlgorithms=$list"
  else
    # "^" puts these first and keeps the classical defaults as fallback.
    echo "-oKexAlgorithms=^$list"
  fi
}
