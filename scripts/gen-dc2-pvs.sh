#!/bin/bash
#
# gen-dc2-pvs.sh
#
# Phase 1 (gather)   : while logged in to CLUSTER 1, export the PVCs and the PV each one is
#                      currently bound to (spec.volumeName) from the PACC namespaces.
# Phase 2 (generate) : build static NFS PV manifests for CLUSTER 2 that point at the same
#                      NFS directories and are pre-bound (claimRef) to the same PVC names.
#
# Usage:
#   ./gen-dc2-pvs.sh gather      # logged in to Cluster 1 (needs oc, jq)
#   ./gen-dc2-pvs.sh generate    # offline, uses the files gathered above (needs jq)
#   ./gen-dc2-pvs.sh all         # gather + generate (logged in to Cluster 1)
#
# Output (relative to this script):
#   pvs-cluster1/<pv-name>.json   raw PV manifests from Cluster 1 (only PVs currently bound)
#   pvs-cluster1/pvcs-<ns>.json   raw PVC lists from Cluster 1
#   pvs-cluster2/<ns>_<pvc>.yaml  one PV manifest per PVC for Cluster 2
#   pvs-cluster2/all-pvs.yaml     all Cluster 2 PV manifests in one file
#
# Apply on Cluster 2:   oc apply -f pvs-cluster2/all-pvs.yaml

set -euo pipefail

NAMESPACES="${NAMESPACES:-ibm-pacc-operators ibm-pacc-pass ibm-pacc-paw ibm-pacc-tm1}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$HERE/pvs-cluster1"
OUT_DIR="$HERE/pvs-cluster2"

die() { echo "ERROR: $*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not found in PATH"; }

gather() {
  need oc; need jq
  oc whoami >/dev/null 2>&1 || die "not logged in to a cluster (oc whoami failed)"
  echo "Gathering from: $(oc whoami --show-server)"
  mkdir -p "$SRC_DIR"
  rm -f "$SRC_DIR"/*.json

  local ns pvc pv count=0
  for ns in $NAMESPACES; do
    oc get pvc -n "$ns" -o json > "$SRC_DIR/pvcs-$ns.json"
    local n
    n=$(jq '.items | length' "$SRC_DIR/pvcs-$ns.json")
    echo "  $ns: $n PVC(s)"
    [ "$n" -eq 0 ] && continue

    # Only the PV each PVC is bound to now, not older Released PVs left from earlier installs.
    while IFS=$'\t' read -r pvc pv; do
      [ -n "$pv" ] || { echo "  WARNING: $ns/$pvc is not bound, skipped" >&2; continue; }
      oc get pv "$pv" -o json > "$SRC_DIR/$pv.json"
      echo "    $pvc -> $pv"
      count=$((count + 1))
    done < <(jq -r '.items[] | [.metadata.name, (.spec.volumeName // "")] | @tsv' "$SRC_DIR/pvcs-$ns.json")
  done
  echo "Gathered $count PV manifest(s) into $SRC_DIR"
}

generate() {
  need jq
  [ -d "$SRC_DIR" ] || die "$SRC_DIR not found, run '$0 gather' on Cluster 1 first"
  mkdir -p "$OUT_DIR"
  rm -f "$OUT_DIR"/*.yaml
  : > "$OUT_DIR/all-pvs.yaml"

  local f ns pvc pv out count=0
  for f in "$SRC_DIR"/pvcs-*.json; do
    [ -e "$f" ] || continue
    while IFS=$'\t' read -r ns pvc pv; do
      [ -n "$pv" ] || continue
      [ -f "$SRC_DIR/$pv.json" ] || die "missing $SRC_DIR/$pv.json (re-run gather)"
      out="$OUT_DIR/${ns}_${pvc}.yaml"

      # Keep only what a static PV needs. Drop uid, resourceVersion, status, finalizers,
      # provisioner annotation and the Cluster 1 claimRef uid/resourceVersion.
      jq --arg ns "$ns" --arg pvc "$pvc" '
        select(.spec.nfs != null) // error("PV \(.metadata.name) is not an NFS volume")
        | {
            apiVersion: "v1",
            kind: "PersistentVolume",
            metadata: {
              name: .metadata.name,
              annotations: { "dr/source-cluster-pv": .metadata.name }
            },
            spec: {
              capacity: .spec.capacity,
              accessModes: .spec.accessModes,
              persistentVolumeReclaimPolicy: "Retain",
              storageClassName: .spec.storageClassName,
              volumeMode: (.spec.volumeMode // "Filesystem"),
              mountOptions: (.spec.mountOptions // []),
              nfs: { server: .spec.nfs.server, path: .spec.nfs.path },
              claimRef: { apiVersion: "v1", kind: "PersistentVolumeClaim", namespace: $ns, name: $pvc }
            }
          }
        | if (.spec.mountOptions | length) == 0 then del(.spec.mountOptions) else . end
      ' "$SRC_DIR/$pv.json" | jq -r '.' > "$out.json"

      if command -v yq >/dev/null 2>&1; then yq -p json -o yaml '.' "$out.json" > "$out"; else cp "$out.json" "$out"; fi  # JSON is valid YAML
      rm -f "$out.json"

      { echo "---"; cat "$out"; } >> "$OUT_DIR/all-pvs.yaml"
      echo "  $ns/$pvc -> $pv"
      count=$((count + 1))
    done < <(jq -r '.items[] | [.metadata.namespace, .metadata.name, (.spec.volumeName // "")] | @tsv' "$f")
  done
  echo "Generated $count PV manifest(s) in $OUT_DIR"
  echo "Apply on Cluster 2 with: oc apply -f $OUT_DIR/all-pvs.yaml"
}

case "${1:-}" in
  gather)   gather ;;
  generate) generate ;;
  all)      gather; generate ;;
  *) echo "Usage: $0 {gather|generate|all}" >&2; exit 2 ;;
esac
