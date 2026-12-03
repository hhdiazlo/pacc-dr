#  Script that gathers the cluster 1 PV manifests and creates the Cluster 2 PV manifest

## Usage
Run these from `scripts/`:
```bash
./gen-dc2-pvs.sh gather     # logged in to Cluster 1: needs oc and jq
./gen-dc2-pvs.sh generate   # offline: builds Cluster 2 manifests from the gathered files
./gen-dc2-pvs.sh all        # both, in one run
```

## What it does
- **Gather:** For each of the four namespaces, it saves `oc get pvc` and then the PV each PVC is bound to now (`spec.volumeName`). Only the current volumes are exported.
- **Generate:** It builds a static NFS PV for each PVC with:
  - the same name, capacity and access mode;
  - the same NFS server and path (for example: `10.11.60.13:/opt/nfs/ms_clusters/...`);
  - `Retain`, `nfs-client-retain` and `nfsvers=4.1`;
  - a `claimRef` pre-binding it to the same PVC name and namespace (no Cluster 1 uid);
  - a `dr/source-cluster-pv` annotation recording the source PV.
- **Safety checks:** It stops with an error if a PV isn't NFS-backed or a gathered file is missing. It skips unbound PVCs with a warning.
- **Namespaces:** Override them with `NAMESPACES="..." ./gen-dc2-pvs.sh all` if needed.

## Output
- `pvs-cluster1/` has the raw Cluster 1 PV and PVC JSON.
- `pvs-cluster2/` has one YAML per PVC, plus [`all-pvs.yaml`](pvs-cluster2/all-pvs.yaml).

## On Cluster 2
```bash
oc apply -f pvs-cluster2/all-pvs.yaml
oc apply -f pvcs/ibm-pacc-paw-pvcs.yaml -f pvcs/ibm-pacc-tm1-pvcs.yaml   # after creating the namespaces
```
- **Order:** Apply the PVs first, or at least before the PVCs bind. The `claimRef` then binds each PV to its PVC automatically.
- **Same data on both clusters:** Cluster 1 must not be running PAW or TM1 against these directories while Cluster 2 is. See the earlier warnings on NFS, secrets and UID ranges.

