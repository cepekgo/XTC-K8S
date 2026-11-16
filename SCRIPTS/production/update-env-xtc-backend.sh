#!/bin/bash
MASTER_PATH="$(pwd)"
DOCKER_REGISTRY="docker.io"
DOCKER_REPO="adminayosatu/images"

KUBE_CONFIG="${MASTER_PATH}/K8S/KUBECONFIG/do-sgp1-k8s-production-xtc-kubeconfig.yaml"

echo "== Initialize K8S" 
export KUBECONFIG=$KUBE_CONFIG

echo "== Create Secret Env"
cd "${MASTER_PATH}/ENV/production/xtc-backend"

kubectl create secret generic "$(basename $(pwd) | tr '[:upper:]' '[:lower:]')-env" \
  --from-file=.env=.env \
  -n xtc \
  --dry-run=client -o yaml | kubectl apply -f -