#!/bin/bash
set -euo pipefail

# Default Node.js version
NODE_VERSION="${1:-22}"
LAYER_NAME="nodejs-mssql-layer"
OUTPUT_DIR="dist"

# tedious 20 (via mssql 12.8) needs Node.js 22+; a Node.js 20 build installs but fails at runtime.
if [[ ! "${NODE_VERSION}" =~ ^[0-9]+$ ]] || (( NODE_VERSION < 22 )); then
  echo "Node.js ${NODE_VERSION} is not supported: this layer needs Node.js 22 or newer." >&2
  exit 1
fi

echo "Building Lambda layer for Node.js ${NODE_VERSION}..."

# Create output directory
mkdir -p "${OUTPUT_DIR}"

# Build the Docker image
docker build \
    --platform linux/amd64 \
    --build-arg NODE_VERSION="${NODE_VERSION}" \
    -t "${LAYER_NAME}:node${NODE_VERSION}" \
    .

# Create a container and extract the layer
CONTAINER_ID=$(docker create "${LAYER_NAME}:node${NODE_VERSION}")
docker cp "${CONTAINER_ID}:/opt/nodejs" "${OUTPUT_DIR}/nodejs"
docker rm "${CONTAINER_ID}"

# Create the zip file
cd "${OUTPUT_DIR}"
ZIP_NAME="${LAYER_NAME}-node${NODE_VERSION}.zip"
rm -f "${ZIP_NAME}"
zip -r "${ZIP_NAME}" nodejs
rm -rf nodejs

echo "Layer created: ${OUTPUT_DIR}/${ZIP_NAME}"
echo ""
echo "To publish to AWS:"
echo "  aws lambda publish-layer-version \\"
echo "    --layer-name ${LAYER_NAME} \\"
echo "    --description 'Node.js ${NODE_VERSION} mssql layer' \\"
echo "    --compatible-runtimes nodejs${NODE_VERSION}.x \\"
echo "    --zip-file fileb://${OUTPUT_DIR}/${ZIP_NAME}"
