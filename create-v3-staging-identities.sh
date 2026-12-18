#!/usr/bin/env bash
# Create two distinct encrypted, staging-only keys without printing either private key.
set -euo pipefail

FOUNDRY_IMAGE="ghcr.io/foundry-rs/foundry@sha256:043752653d5be351c71709091b3db97c4421c907eb40ea294195e7f532aadf46"
ROOT="${STAGING_KEYSTORE_ROOT:-}"

fail() { echo "BLOCKED: $*" >&2; exit 1; }
case "$ROOT" in
  /?*/?*) ;;
  *) fail "STAGING_KEYSTORE_ROOT must name a dedicated, private keystore directory (an absolute path)" ;;
esac

create_identity() {
  local name="$1"
  local target="$ROOT/$name"
  install -d -m 700 "$target"

  mapfile -t files < <(find "$target" -maxdepth 1 -type f -printf '%f\n' | sort)
  if [ "${#files[@]}" -gt 1 ]; then
    fail "$target contains more than one file; refusing to guess which identity is authoritative"
  fi
  if [ "${#files[@]}" = "1" ]; then
    jq -e '
      .version == 3 and
      (.id | type == "string") and
      ((.crypto // .Crypto) | type == "object")
    ' "$target/${files[0]}" >/dev/null \
      || fail "$target/${files[0]} is not a valid encrypted V3 keystore"
    chmod 600 "$target/${files[0]}"
    echo "Existing encrypted staging $name identity found; preserving it."
    return
  fi

  echo
  echo "Create the encrypted staging $name key. Enter and retain a strong, unique password."
  docker run -it --rm -u "$(id -u):$(id -g)" \
    -v "$target:/keystore" \
    --entrypoint cast "$FOUNDRY_IMAGE" \
    wallet new /keystore "systema-forge-v3-$name" --password

  mapfile -t files < <(find "$target" -maxdepth 1 -type f -printf '%f\n' | sort)
  [ "${#files[@]}" = "1" ] || fail "$name creation did not produce exactly one keystore"
  chmod 600 "$target/${files[0]}"
  jq -e '
    .version == 3 and
    (.id | type == "string") and
    ((.crypto // .Crypto) | type == "object")
  ' "$target/${files[0]}" >/dev/null \
    || fail "$name creation did not produce a valid encrypted V3 keystore"
}

install -d -m 700 "$ROOT"
echo "This creates disposable World Chain Sepolia identities only. It does not fund, deploy, sign, or mint."
echo "The deployer and verifier are separate because deployment authority must not become checkpoint authority."
echo
echo "deployer address:"
create_identity deployer
echo
echo "verifier address:"
create_identity verifier
echo
echo "Back up both encrypted files and their passwords before funding either address."
echo "Only their public addresses should enter deployment configuration or documentation."
