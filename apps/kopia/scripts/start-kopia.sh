#!/bin/sh
set -eu

config_path="${KOPIA_CONFIG_PATH:-/app/config/repository.config}"
config_dir="$(dirname "$config_path")"
repository_path="${KOPIA_REPOSITORY_PATH:-/repository}"
public_host="${KOPIA_PUBLIC_HOST:?KOPIA_PUBLIC_HOST is required}"
identity="${KOPIA_SERVER_IDENTITY:-kopia-server}"
identity_host="${KOPIA_SERVER_IDENTITY_HOST:-kopia-server}"
cache_dir="${KOPIA_CACHE_DIRECTORY:-/app/cache}"
log_dir="${KOPIA_LOG_DIR:-/app/logs}"
tls_dir="${KOPIA_TLS_DIR:-/app/tls}"
cert_file="$tls_dir/server.crt"
key_file="$tls_dir/server.key"
listen_address="${KOPIA_SERVER_LISTEN_ADDRESS:-0.0.0.0:51515}"
acl_marker="$config_dir/acl-initialized"

mkdir -p "$config_dir" "$cache_dir" "$log_dir" "$tls_dir"

if [ ! -f "$config_path" ]; then
  if ! kopia repository create filesystem \
      --path="$repository_path" \
      --override-username="$identity" \
      --override-hostname="$identity_host"; then
    kopia repository connect filesystem \
      --path="$repository_path" \
      --override-username="$identity" \
      --override-hostname="$identity_host"
  fi
fi

if [ ! -f "$acl_marker" ]; then
  kopia server acl enable --reset
  kopia server acl add --overwrite --user '*@*' --access READ --target type=snapshot
  kopia server acl add --overwrite --user '*@*' --access READ --target type=policy
  : > "$acl_marker"
fi

generate_tls=0
if [ ! -s "$cert_file" ] || [ ! -s "$key_file" ]; then
  rm -f "$cert_file" "$key_file"
  generate_tls=1
fi

if [ "$generate_tls" -eq 0 ]; then
  fingerprint="$(
    sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p' "$cert_file" |
      sed '1d;$d' |
      tr -d '\r\n' |
      base64 -d |
      sha256sum |
      cut -d' ' -f1 |
      tr '[:lower:]' '[:upper:]'
  )"
  printf '%s\n' "$fingerprint" > "$config_dir/server-cert.sha256"
  printf 'KOPIA SERVER CERT SHA256: %s\n' "$fingerprint"
fi

set -- server start \
  --address="$listen_address" \
  --no-ui \
  --no-control-api \
  --tls-cert-file="$cert_file" \
  --tls-key-file="$key_file"

if [ "$generate_tls" -eq 1 ]; then
  set -- "$@" --tls-generate-cert --tls-generate-cert-name="$public_host"
fi

exec kopia "$@"
