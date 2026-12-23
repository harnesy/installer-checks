#!/bin/bash
# Encrypts the folder report/ into report.enc.
set -euo pipefail
[ -d report ] || { echo "no report"; exit 0; }
COPYFILE_DISABLE=1 tar -cf report.tar report
openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass env:PACKAGES_KEY -in report.tar -out report.enc
rm -rf report report.tar
