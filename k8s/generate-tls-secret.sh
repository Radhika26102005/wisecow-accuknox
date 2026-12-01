#!/usr/bin/env bash
# Generates a self-signed TLS certificate and stores it in a Kubernetes TLS Secret
# for local/testing clusters (Minikube, kind, Docker Desktop).
set -euo pipefail

DOMAIN="${1:-wisecow.local}"
SECRET_NAME="${2:-wisecow-tls}"
NAMESPACE="${3:-default}"

CERT_FILE="$(mktemp)"
KEY_FILE="$(mktemp)"
trap 'rm -f "$CERT_FILE" "$KEY_FILE"' EXIT

openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
	-keyout "$KEY_FILE" \
	-out "$CERT_FILE" \
	-subj "/CN=${DOMAIN}/O=wisecow" \
	-addext "subjectAltName=DNS:${DOMAIN}"

kubectl create secret tls "$SECRET_NAME" \
	--cert="$CERT_FILE" \
	--key="$KEY_FILE" \
	--namespace="$NAMESPACE" \
	--dry-run=client -o yaml | kubectl apply -f -

echo "TLS secret '$SECRET_NAME' configured for '$DOMAIN' in namespace '$NAMESPACE'."
