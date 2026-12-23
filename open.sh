#!/bin/bash
# Opens the encrypted packages of <what> (mac, windows) into packages/.
set -euo pipefail
what=${1:?mac or windows}
gh release download "${PACKAGES:?the release that holds them}" -p "$what.enc" -D .
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass env:PACKAGES_KEY -in "$what.enc" -out packages.tar
mkdir -p packages && tar -xf packages.tar -C packages
rm -f packages.tar "$what.enc"
