#!/usr/bin/env bash
# Copy to config.sh and adjust. config.sh is gitignored.

# Directory the retrieval tool runs from.
WORK_DIR="${HOME}/cold-storage-retrieval"

# Command that restores one tenant's archives.
# It is invoked as: $RETRIEVE_CMD <tenant-id> <manifest-csv>
# Replace with whatever your storage tier exposes, for example:
#   RETRIEVE_CMD="node restore.js"
#   RETRIEVE_CMD="python -m myrestore"
#   RETRIEVE_CMD="./bin/restore"
RETRIEVE_CMD="./bin/restore"

# Layout, relative to WORK_DIR.
MANIFEST_DIR="data/manifests"     # one CSV per tenant, listing archives to restore
MANIFEST_SUFFIX="-archives.csv"   # <tenant-id><suffix>
DOWNLOAD_DIR="data/downloaded"    # restored archives land here, one dir per tenant
OUTPUT_DIR="data/output"          # processed output, one dir per tenant
LOG_DIR="logs"

# Retry policy. Cold storage restores fail often and for transient reasons,
# so the default is patient rather than fast.
MAX_RETRIES=50
RETRY_DELAY=120                   # seconds between attempts
POLL_INTERVAL=10                  # seconds between progress samples
