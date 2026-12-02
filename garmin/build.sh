#!/usr/bin/env bash
# Compila "Flessioni" per Garmin Venu 4.
# Richiede Connect IQ SDK (comando `monkeyc` nel PATH) e Java 17+.
set -euo pipefail
cd "$(dirname "$0")"

KEY="${CIQ_KEY:-$HOME/.Garmin/ConnectIQ/developer_key.der}"
mkdir -p dist

if [ ! -f "$KEY" ]; then
    mkdir -p "$(dirname "$KEY")"
    openssl genrsa -out "$KEY.pem" 4096
    openssl pkcs8 -topk8 -inform PEM -outform DER -in "$KEY.pem" -out "$KEY" -nocrypt
    rm -f "$KEY.pem"
    echo "Chiave di firma creata in $KEY"
fi

for device in venu445mm venu441mm; do
    echo "→ $device"
    monkeyc -f monkey.jungle -d "$device" -y "$KEY" -r -w \
        -o "dist/flessioni-$device.prg"
done

ls -l dist
