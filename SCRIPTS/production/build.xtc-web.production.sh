#!/bin/bash
set -euo pipefail

MASTER_PATH="$(pwd)"
DOCKER_REGISTRY="docker.io"
DOCKER_REPO="adminayosatu/images"

KUBE_CONFIG="${MASTER_PATH}/K8S/KUBECONFIG/do-sgp1-k8s-production-xtc-kubeconfig.yaml"

#=============================================================================
# MAIN CONFIG
#=============================================================================
BRANCH="production"
REPO_NAME="xtc-web"
REPO_SLUG=$(echo "$REPO_NAME" | tr '[:upper:]' '[:lower:]')

KUBE_NAMESPACE="xtc"
KUBE_PREFIX_NAME="${KUBE_NAMESPACE}-${REPO_SLUG}"
KUBE_DEPLOYMENT="${KUBE_PREFIX_NAME}-app"
KUBE_SECRET_ENV="${REPO_SLUG}-env"
IMAGE_NAME="${KUBE_PREFIX_NAME}"
#=============================================================================


CODE_PATH="${MASTER_PATH}/CODE/$REPO_NAME"
DEPLOY_PATH="${MASTER_PATH}/DEPLOY"
DEVOPS_DIR="devops"
BUILD_PATH="$DEPLOY_PATH/$REPO_NAME/$DEVOPS_DIR"

echo "=== Clear Docker ==="
docker image prune -a -f

echo "=== Clear DEPLOY ==="
rm -rf $DEPLOY_PATH/$REPO_NAME

echo "=== Prepare ==="
echo "== Initialize K8S" 
export KUBECONFIG=$KUBE_CONFIG


echo "== Initialize Code ==="
cd "$DEPLOY_PATH"
git clone -b "$BRANCH" "git@github.com:IT-RIN-AYOSATU/${REPO_NAME}.git"


echo "== Initialize Config ==="
mkdir -p "$BUILD_PATH"

cp "${MASTER_PATH}/CONFIG/$REPO_NAME/$BRANCH/docker/Dockerfile"  "$DEPLOY_PATH/$REPO_NAME"
cp -r "${MASTER_PATH}/CONFIG/$REPO_NAME/$BRANCH/k8s" "$BUILD_PATH/"
cp "${MASTER_PATH}/CONFIG/$REPO_NAME/$BRANCH/config/nginx.conf" "$BUILD_PATH/"

echo "=== Import ENV ==="
kubectl get secret "${REPO_SLUG}-env" -n "$KUBE_NAMESPACE" -o jsonpath="{.data.\.env}" | base64 -d > "$BUILD_PATH/.env-prod"

echo "=== Build ==="
cd "$DEPLOY_PATH/$REPO_NAME"
SHORT_SHA=$(git rev-parse --short HEAD)

IMAGE_TAG="${SHORT_SHA}"
IMAGE_FULL="${DOCKER_REGISTRY}/${DOCKER_REPO}:${IMAGE_NAME}-${BRANCH}-${IMAGE_TAG}"
IMAGE_LATEST="${DOCKER_REGISTRY}/${DOCKER_REPO}:${IMAGE_NAME}-${BRANCH}-latest"

#############################
## BUIILD IMAGE
#############################
OS="$(uname -s)"
PLATFORM=""

case "$OS" in
    Darwin)
        PLATFORM="--platform linux/amd64"
        ;;
    Linux)
        PLATFORM=""
        ;;
    *)
        echo "Unsupported OS: $OS"
        exit 1
        ;;
esac

if [ -n "$PLATFORM" ]; then
    docker buildx build --progress=plain $PLATFORM --load -t "$IMAGE_FULL" .
else
    docker build --progress=plain -t "$IMAGE_FULL" .
fi
#############################

echo "=== Tag ==="
echo "IMAGES FULL: $IMAGE_FULL" 
echo "IMAGES LATEST: $IMAGE_LATEST"
docker tag "$IMAGE_FULL" "$IMAGE_LATEST"

echo "=== Push ==="
docker push "$IMAGE_FULL"
docker push "$IMAGE_LATEST"

echo "=== Deploy Kubernetes ==="
kubectl apply -f "$BUILD_PATH/k8s/deployment.yaml"
kubectl apply -f "$BUILD_PATH/k8s/hpa.yaml"

echo "=== Restart Rollout ==="
kubectl rollout restart "deployment/$KUBE_DEPLOYMENT" -n "$KUBE_NAMESPACE"

echo "=== Wait ==="
kubectl rollout status deployment/"$KUBE_DEPLOYMENT" -n "$KUBE_NAMESPACE" --timeout=300s

echo "=== Pods ==="
kubectl get pods -n "$KUBE_NAMESPACE" | grep "$REPO_SLUG"

echo "Done"
echo "Image : $IMAGE_FULL"

