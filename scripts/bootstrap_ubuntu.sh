#!/usr/bin/env bash
# One-shot environment setup for Ubuntu 24.04 (used by CI and the Dockerfile).
#   sudo scripts/bootstrap_ubuntu.sh
# Installs: Icarus Verilog 14 (built from a pinned commit; the apt package is v12 and cannot
# compile the testbenches), Clang/LLD, GCC (rv32 via riscv64-linux-gnu-gcc), Yosys, Python 3.
set -euo pipefail
IVERILOG_COMMIT=eb2f75a2a2dc3ef110a323b0e32b08f162b05eae   # Icarus Verilog 14.0 (devel) used for all reported results
PREFIX=${IVERILOG_PREFIX:-/opt/iverilog14}

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq build-essential autoconf gperf bison flex git make g++ \
  clang lld llvm gcc-riscv64-linux-gnu binutils-riscv64-linux-gnu yosys python3 python3-pip

if [ ! -x "$PREFIX/bin/iverilog" ]; then
  tmp=$(mktemp -d)
  git clone -q https://github.com/steveicarus/iverilog.git "$tmp/iverilog"
  git -C "$tmp/iverilog" checkout -q "$IVERILOG_COMMIT"
  (cd "$tmp/iverilog" && sh autoconf.sh && ./configure --prefix="$PREFIX" && make -j"$(nproc)" && make install)
  rm -rf "$tmp"
fi
echo "Icarus: $("$PREFIX/bin/iverilog" -V | head -1)"
echo "Add to PATH:  export PATH=$PREFIX/bin:\$PATH"
