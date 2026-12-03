# DR Approach - Installation process for PACC v3.1.11 on a Second Datacenter (DC2)  

```bash
export WORKDIR=<TODO: REPLACE WITH WORKDIR>
```

## Prep work DC2 cluster 2
[Generating required environment variables documentation](https://www.ibm.com/docs/en/planning-analytics/3.1.0?topic=install-generating-required-environment-variables)

1. Crate a file `$WORKDIR/set-env.sh` with the following values (Sample below)

    ```bash
    #!/bin/bash
    export OPERATOR_NAMESPACE=ibm-pacc-operators
    export PAW_NAMESPACE=ibm-pacc-paw
    export PASS_NAMESPACE=ibm-pacc-pass
    export TM1_NAMESPACE=ibm-pacc-tm1

    export CASE_BUNDLE_PATH=$WORKDIR/ibm-pacc
    ```
2. Update permissions
    ```bash
    cd $WORKDIR
    chmod u+x set-env.sh
    ```

3. Run script

    ```bash
    cd $WORKDIR
    ./set-envs.sh  
    ```
4. Confirm values

    ```bash
    echo $OPERATOR_NAMESPACE`
    echo $PAW_NAMESPACE
    ```
##  Cluster 2: Generate namespaces / projects

### Create the consolidated namespaces.yaml file

Run this full command

```bash
cat <<EOF > namespaces.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: ${OPERATOR_NAMESPACE}
  labels:
    app.kubernetes.io/name: ibm-pacc
---
apiVersion: v1
kind: Namespace
metadata:
  name: ${PAW_NAMESPACE}
  labels:
    app.kubernetes.io/name: ibm-pacc
    app.kubernetes.io/managed-by: ibm-pacc-operators
---
apiVersion: v1
kind: Namespace
metadata:
  name: ${TM1_NAMESPACE}
  labels:
    app.kubernetes.io/name: ibm-pacc
    app.kubernetes.io/managed-by: ibm-pacc-operators
---
apiVersion: v1
kind: Namespace
metadata:
  name: ${PASS_NAMESPACE}
  labels:
    app.kubernetes.io/name: ibm-pacc
    app.kubernetes.io/managed-by: ibm-pacc-operators
EOF
```

### Login to cluster DC 2

Example:
```bash
oc login --token=sha256~xxxxxxxkmOMM9lgqDGy1EyYYPVS --server=https://<host>:6443
```

### Create namespaces

#### [POCs] Validate you have a proviledged role (POCs = cluster-admin)

>>>>> **Note: cluster-admin prerequisite will be removed in newer versions**

```bash
# test project creation 
oc new-project test

# if fails... add your user name
oc adm policy add-cluster-role-to-user cluster-admin <your-username>
```
## Create namespaces (from file)

```bash
oc apply -f namespaces.yaml`
```

## Create image pull secret for each namespace

###  "ibm-pacc-operators"
$`oc create secret docker-registry ibm-entitlements-key 
  --docker-username="iamapikey" 
  --docker-password="$ENTITLEMENT_KEY" 
  --docker-email="$USER_EMAIL" 
  --docker-server="cp.icr.io" 
  -n ibm-pacc-operators`

### "ibm-pacc-paw"
$`oc create secret docker-registry ibm-entitlements-key  --docker-username="iamapikey"  --docker-password="$ENTITLEMENT_KEY"  --docker-email="$USER_EMAIL" --docker-server="cp.icr.io" -n ibm-pacc-paw`

### "ibm-pacc-pass"
$`oc create secret docker-registry ibm-entitlements-key  --docker-username="iamapikey" --docker-password="$ENTITLEMENT_KEY"  --docker-email="$USER_EMAIL" --docker-server="cp.icr.io" -n ibm-pacc-pass`

### "ibm-pacc-tm1"
$`oc create secret docker-registry ibm-entitlements-key  --docker-username="iamapikey"  --docker-password="$ENTITLEMENT_KEY"  --docker-email="$USER_EMAIL>" --docker-server="cp.icr.io" -n ibm-pacc-tm1`

## Create OIDC secret with new oidc_config.json file for the new redirect URL

- secret name: oidc-config-custom

### create OIDC json configuration file: `oidc_config.json`

>>>>> Important:  Upate the rediretURI with the route that will be created depending on the cluster namespace and domain

>>>>>  Also update the redirect login url here to match the redirectURI from the oidc.json 

Content sample:

```json
  {
    "issuer": "https://<host>/oidc/endpoint/default/.well-known/openid-configuration",
    "clientId": "",
    "clientSecret": "",
    "redirectURI": "https://gateway-ibm-pacc-sampledomain/login"
  }
```
**NOTE:** the file key MUST be "oidc.json"

Repeate the process for each namespace. I have added it to:

* ibm-pacc-operators
* ibm-paccc-paw

```bash
#Change to ibm-pacc-operators
oc project $OPERATOR_NAMESPACE
# Change to the right folder
cd $WORKDIR
# Create secret
oc create secret generic oidc-config-custom --from-file=oidc.json=./assets/oidc_config.json -n $OPERATOR_NAMESPACE 

# create secret in the ibm-pacc-paw namespace
oc create secret generic oidc-config-custom --from-file=oidc.json=./assets/oidc_config.json -n $PAW_NAMESPACE
```


# PVs - PVCs

## How to do it
PVs are cluster-scoped, so you can't move them from Cluster 1 to Cluster 2. Instead, create new static PVs on Cluster 2 that point at the same directories:

For example, in the tested configuration:

- **Server and path:** Use the same `nfs.server` and `nfs.path` as Cluster 1.
- **Policy and class:** Set `persistentVolumeReclaimPolicy: Retain` and `storageClassName: nfs-client-retain`.
- **Pre-binding:** Set `claimRef` to the target PVC (namespace and name), so only that PVC can claim it.
- **Mount options:** Add `mountOptions: [nfsvers=4.1]`.
- **PVCs:** Use the cleaned PVCs in `assets/pvcs/`, and add `volumeName: <pv>` if you don't rely on `claimRef` alone.


## What to watch for

1. **Don't run both clusters on the same directories at once.** NFS doesn't enforce the RWO setting between clusters. If Cluster 1 and Cluster 2 both mount the Mongo, MySQL, Redis or TM1 directories while running, you will probably corrupt data. Scale down or stop PAW and TM1 on Cluster 1 before starting them on Cluster 2. This also applies to a DR test, so Cluster 1 is effectively the standby.
2. **Secrets must match the data.** The databases hold credentials and keys created at install time. These include `pa-mongo-db-creds`, `pa-tls-cert`, and the cookie and credential-store keys from the `pa-config-secret-*` jobs. If Cluster 2's operator generates new secrets, the old data may be unreadable or fail authentication. Export these secrets from Cluster 1 too and apply them before the operator runs. I haven't exported them yet.
3. **File ownership.** OpenShift assigns each namespace a UID range. If the pods in Cluster 2 run as different UIDs from the files on NFS, you can get `permission denied`. I haven't checked this. You can compare `openshift.io/sa.scc.uid-range` on the Cluster 1 namespaces and set the same value on Cluster 2.
4. **NFS export access.** You said the server is reachable. The export must also allow the Cluster 2 node IPs, with `no_root_squash` or equivalent, as it does today.
5. **Consistency.** The data you reuse is whatever was on disk when Cluster 1 stopped. Stop Cluster 1 cleanly rather than copying the live data.


# Execute PVs and PVCs scripts

Use the script [gen-dc-pvs.sh](./scripts/gen-dc2-pvs.sh) from [gen-dc2-pvs_README](./scripts/gen-dc2-pvs_README.md)

```bash
oc apply -f pvs-cluster2/all-pvs.yaml
oc apply -f pvcs/ibm-pacc-paw-pvcs.yaml -f pvcs/ibm-pacc-tm1-pvcs.yaml   # after creating the namespaces
```
# Secrets and ConfigMaps

## Secrets

>>> **Do NOT copy the following secrets**
ibm-pacc-paw
  ** pa-tls-cert.yaml
  ** pa-ingress-cert.yaml

```bash
cd $WORKDIR/scripts
./deploy-secrets.sh 

# [RESULT]
Target cluster : https://api.ms-paw2.cp.fyre.ibm.com:6443
Backup source  : https://api.ms-paw1.cp.fyre.ibm.com:6443
  ibm-pacc-operators/ibm-entitlements-key: ok
  ibm-pacc-operators/pacc-operator-sa-dockercfg-p822g: skipped (generated by OpenShift)
  ibm-pacc-operators/pass-operator-sa-dockercfg-z2274: skipped (generated by OpenShift)
  ibm-pacc-operators/paw-operator-sa-dockercfg-hlzz9: skipped (generated by OpenShift)
  ibm-pacc-operators/tm1-operator-sa-dockercfg-8vshf: skipped (generated by OpenShift)
  ibm-pacc-pass/ibm-entitlements-key: ok
  ibm-pacc-pass/tm1web-scaling-service-account-dockercfg-x7lcc: skipped (generated by OpenShift)
  ibm-pacc-paw/pa-config-secret-dockercfg-jrmxd: skipped (generated by OpenShift)
  ibm-pacc-paw/pa-cookie-key: ok
  ibm-pacc-paw/pa-credential-store-key: ok
  ibm-pacc-paw/pa-db-creds: ok
  ibm-pacc-paw/pa-java-truststore-credential: ok
  ibm-pacc-paw/pa-mongo-db-creds: ok
  ibm-pacc-paw/pa-monitor-service-account-dockercfg-h7ccz: skipped (generated by OpenShift)
  ibm-pacc-paw/pa-watsonx-config-keys: ok
  ibm-pacc-paw/paw-br-sa-dockercfg-6mwkq: skipped (generated by OpenShift)
  ibm-pacc-paw/root-creds: ok
  ibm-pacc-tm1/all-ca-certs: ok
  ibm-pacc-tm1/common-serviceaccount-dockercfg-fndkp: skipped (generated by OpenShift)
  ibm-pacc-tm1/config-internal: ok
  ibm-pacc-tm1/config-public: ok
  ibm-pacc-tm1/config-tm1-log: ok
  ibm-pacc-tm1/jwt-secrets: ok
  ibm-pacc-tm1/mongo-creds: ok
  ibm-pacc-tm1/pa-mongo-db-creds: ok
  ibm-pacc-tm1/root-creds: ok
  ibm-pacc-tm1/tm1-daemon-serviceaccount-dockercfg-d8qw2: skipped (generated by OpenShift)
Secret summary: 17 applied, 10 skipped, 0 failed

```

## ConfigMaps

>>> **Do NOT copy the following configMaps from any of the namespaces**

  * kube-root-ca.crt.yaml
  * openshift-service-ca.crt.yaml
  * pa-tls-cacerts.yaml

```bash
cd $WORKDIR/dc2-assets
./deploy-configmaps.sh 

# [Output]
Target cluster : https://api.ms-paw2.cp.fyre.ibm.com:6443
Backup source  : https://api.ms-paw1.cp.fyre.ibm.com:6443
  ibm-pacc-pass/canonical-configmap: ok
  ibm-pacc-pass/pa-evalservice-configmap: ok
  ibm-pacc-pass/pa-tm1web-configmap: ok
  ibm-pacc-pass/pa-tm1webproxy-configmap: ok
  ibm-pacc-pass/scalingalgorithm-configmap: ok
  ibm-pacc-pass/targetstate-configmap: ok
  ibm-pacc-tm1/tm1publisher: ok
  ibm-pacc-tm1/tm1publishersvc: ok
  ibm-pacc-tm1/tm1pvc: ok
  ibm-pacc-tm1/tm1replica: ok
  ibm-pacc-tm1/tm1replicasvc: ok
  ibm-pacc-tm1/tm1scfg: ok
ConfigMap summary: 12 applied, 0 skipped, 0 failed
```

---------
# Stop cluster 1 -----

## STEP 1 Gracefullly stop TM1
Login to cluster 1
``` bash
# login to cluster 1
oc login ...
# value should be ibm-pacc-tm1
echo $TM1_NAMESPACE
# -- incorrect oc patch TM1 -n $TM1_NS --type=merge -p '{"spec":{"shutdown":true}}'
oc patch TM1 pae -n $TM1_NAMESPACE --type=merge -p '{"spec":{"shutdown":"true"}}'
```

## STEP 2 Gracefully stop PAW and PAS

The `TM1` CR is the only Planning Analytics CR with a `spec.shutdown` field. `PlanningAnalytics`, `PAWorkspace` and `PASSService` have none, so PAW and PASS are stopped by stopping the operators and then scaling the workloads down.

Workloads in cluster 1 (checked with `oc get`):

| Namespace | Workloads | How to stop |
|---|---|---|
| `ibm-pacc-operators` | 4 deployments: `pacc-operator`, `pass-operator`, `paw-operator`, `tm1-operator` (1 replica each) | `oc scale` to 0 |
| `ibm-pacc-paw` | 42 deployments (1 replica each), no statefulsets: `gateway`, `bss`, `prism-*`, `share-*`, `mongo-data1-3`, `mysql-*`, `redis-data1-3`, `sentinel-data1-3`, `wa-proxy`, `tm1proxy`, `user-admin`, `wml`, and others | `oc scale` to 0 |
| `ibm-pacc-pass` | No deployments or statefulsets. Pods `evalservice`, `tm1web` and `tm1webproxy` are owned by the `scalingalgorithm` cronjob (runs every minute), which creates and scales them | Suspend the cronjob, delete its jobs, delete the pods |
| `ibm-pacc-tm1` | Deployments `async-handler`, `authorization`, `batch-handler` and statefulsets `tm1-daemon`, `tm1-gateway`, all scaled by the TM1 operator | `spec.shutdown` (STEP 1) |

``` bash
export OPERATOR_NAMESPACE=ibm-pacc-operators
export PAW_NS=ibm-pacc-paw
export PASS_NS=ibm-pacc-pass
export TM1_NS=ibm-pacc-tm1

# 1. Confirm the TM1 shutdown from STEP 1 has finished (all replicas 0)
oc get deploy,sts -n $TM1_NS

# 2. Stop the operators so they do not recreate the workloads
oc scale deployment --all --replicas=0 -n $OPERATOR_NAMESPACE

# 3. PASS: suspend the scalingalgorithm cronjob, remove its jobs, then delete the PASS pods
oc patch cronjob scalingalgorithm -n $PASS_NS --type=merge -p '{"spec":{"suspend":true}}'
oc delete job --all -n $PASS_NS
oc delete pod -l app=pass -n $PASS_NS

# 4. PAW: scale all deployments to 0
oc scale deployment --all --replicas=0 -n $PAW_NS

# 5. Verify no pods are left
oc get pods -n $PASS_NS
oc get pods -n $PAW_NS
oc get pods -n $TM1_NS
```

To start the workloads again in the same cluster (not part of the DR cutover to cluster 2):

``` bash
# 1. Start the operators; they reconcile the CRs
oc scale deployment --all --replicas=1 -n $OPERATOR_NAMESPACE

# 2. Start TM1
oc patch TM1 pae -n $TM1_NS --type=merge -p '{"spec":{"shutdown":"false"}}'

# 3. Resume the PASS cronjob; its next run recreates the evalservice, tm1web and tm1webproxy pods
oc patch cronjob scalingalgorithm -n $PASS_NS --type=merge -p '{"spec":{"suspend":false}}'

# 4. Check. If the PAW deployments stay at 0, scale them back manually (all ran with 1 replica)
oc get pods -n $PAW_NS
# oc scale deployment --all --replicas=1 -n $PAW_NS
oc get pods -n $PASS_NS
oc get pods -n $TM1_NS
oc get paworkspaces -n $PAW_NS
```

# Cluster 2 SETUP ---- CONTINUE -----

##  Login to cluster 2
```bash
# login to cluster 2
oc login --token=sha256~cDSHD8iXFUDNTN_Y91Dx7oCFLEeULP32b-JHjif6q1I --server=https://api.ms-paw2.cp.fyre.ibm.com:6443

```

## Installing operators 

In the working directory

```bash
echo $WORKDIR
cd $WORKDIR
./set-env.sh 
echo "operator: $OPERATOR_NAMESPACE"

# Change to your `ibm-pacc` folder
# Example:
cd $WORKDIR/ibm-pacc

./inventory/pacc/files/launch.sh $OPERATOR_NAMESPACE
```
[Output]
```bash
Verifying permissions for user: ibm-pacc-tm1/api-ms-paw2-cp-fyre-ibm-com:6443/kube:admin
 Can create serviceaccounts in namespace 'ibm-pacc-operators'
 Can create deployments in namespace 'ibm-pacc-operators'
 Can create secrets in namespace 'ibm-pacc-operators'
 Can create clusterroles 
 Can create clusterrolebindings 
 Can create customresourcedefinitions 
 Permission checks passed.
ℹ️ Environment variable OPERATOR_PULL_SECRET is not set. Skipping pull secret check.
🔄 Processing /Users/hhdiazlo/Library/CloudStorage/Box-Box/box_hhdl-work/hhdl-ibm/all_hhdl_installations/planning-analytics-certified-containers/ocp-dr-approach/ibm-pacc/inventory/pacc/files/yaml/pass/pass.yaml
customresourcedefinition.apiextensions.k8s.io/passservices.pa.cpd.ibm.com created
serviceaccount/pass-operator-sa created
clusterrole.rbac.authorization.k8s.io/pass-operator-role created
clusterrolebinding.rbac.authorization.k8s.io/pass-operator-rolebinding-ibm-pacc-operators created
deployment.apps/pass-operator created
🔄 Processing /Users/hhdiazlo/Library/CloudStorage/Box-Box/box_hhdl-work/hhdl-ibm/all_hhdl_installations/planning-analytics-certified-containers/ocp-dr-approach/ibm-pacc/inventory/pacc/files/yaml/paw/paw.yaml
customresourcedefinition.apiextensions.k8s.io/paworkspaces.paw.pa.ibm.com created
serviceaccount/paw-operator-sa created
clusterrole.rbac.authorization.k8s.io/paw-operator-role created
clusterrolebinding.rbac.authorization.k8s.io/paw-operator-rolebinding-ibm-pacc-operators created
deployment.apps/paw-operator created
🔄 Processing /Users/hhdiazlo/Library/CloudStorage/Box-Box/box_hhdl-work/hhdl-ibm/all_hhdl_installations/planning-analytics-certified-containers/ocp-dr-approach/ibm-pacc/inventory/pacc/files/yaml/paw/pawcustomsizings.yaml
customresourcedefinition.apiextensions.k8s.io/pawcustomsizings.paw.pa.ibm.com created
🔄 Processing /Users/hhdiazlo/Library/CloudStorage/Box-Box/box_hhdl-work/hhdl-ibm/all_hhdl_installations/planning-analytics-certified-containers/ocp-dr-approach/ibm-pacc/inventory/pacc/files/yaml/tm1/tm1.yaml
customresourcedefinition.apiextensions.k8s.io/tm1s.tm1s.ibm.com created
serviceaccount/tm1-operator-sa created
clusterrole.rbac.authorization.k8s.io/tm1-operator-role created
clusterrolebinding.rbac.authorization.k8s.io/tm1-operator-rolebinding-ibm-pacc-operators created
deployment.apps/tm1-operator created
🔄 Processing /Users/hhdiazlo/Library/CloudStorage/Box-Box/box_hhdl-work/hhdl-ibm/all_hhdl_installations/planning-analytics-certified-containers/ocp-dr-approach/ibm-pacc/inventory/pacc/files/yaml/pa/pa.yaml
customresourcedefinition.apiextensions.k8s.io/planninganalytics.pa.pa.ibm.com created
serviceaccount/pacc-operator-sa created
clusterrole.rbac.authorization.k8s.io/pacc-operator-role created
clusterrolebinding.rbac.authorization.k8s.io/pacc-operator-crb-ibm-pacc-operators created
deployment.apps/pacc-operator created
✅ Done.
```

# Cluster 2 ------ DR Fail over ------
## Create instance / apply definition

```bash
cd $WORKDIR/dc2-assets
oc apply -f ./pacc-cr_DC-2.yaml
```

## Start Databases
* In PA -> Administration
* Databases
* Select database and **START**

## Validate deployment

```bash
oc project $OPERATOR_NAMESPACE
oc get pods

# expected output
NAME                             READY   STATUS    RESTARTS   AGE
pacc-operator-7787d5ffdf-7d9wh   1/1     Running   0          7m57s
pass-operator-79494ff896-bgd8f   1/1     Running   0          2m2s
paw-operator-5dc6f455df-cpccx    1/1     Running   0          2m12s
tm1-operator-86957c697f-w27kh    1/1     Running   0          29s

oc project $PAW_NAMESPACE
# expected output
pa-config-secret-paw-cookie-key-j2vfx               0/1     Completed   0          75m
pa-config-secret-paw-credential-store-key-ct445     0/1     Completed   0          75m
pa-config-secret-tls-nbcrq                          0/1     Completed   0          75m
pa-config-secret-watsonx-config-keys-b8g4l          0/1     Completed   0          75m
pa-content-5856f799c-69rhh                          1/1     Running     0          80m
pa-predict-76df78fd97-jcv26                         1/1     Running     0          80m
palm-service-74549f5cbf-cwmdz                       1/1     Running     0          80m
paqa-service-6c87f66f8c-jdclp                       1/1     Running     0          80m
paw-ui-api-7d99f9c7cb-dsczt                         1/1     Running     0          80m
pdf-service-5c88fc6444-s2l79                        1/1     Running     0          80m
plan-service-cf5bc885f-ktvft                        1/1     Running     0          80m
prism-app-7f79d7b9f-8fbzv                           1/1     Running     0          81m
prism-platform-5b4fb48447-7ljc6                     1/1     Running     0          81m
prism-proxy-78d8d9fc9f-44v7x                        1/1     Running     0          81m
redis-data1-5889874b5c-n2hpx                        1/1     Running     0          81m
redis-data2-688c946869-85mrf                        1/1     Running     0          81m
redis-data3-5f65bc9886-km9bw                        1/1     Running     0          81m
sentinel-data1-7cc9dc57b4-j7gt8                     1/1     Running     0          81m
sentinel-data2-7c6464c6f5-fvr47                     1/1     Running     0          81m
sentinel-data3-76dcf65f5b-srhgr                     1/1     Running     0          81m
share-app-67db78f5c-s6mtq                           1/1     Running     0          80m
share-platform-f594684bb-nkltj                      1/1     Running     0          80m
share-proxy-7675c56c5d-fvqj7                        1/1     Running     0          80m
tm1proxy-566d5d6f4c-zjbqt                           1/1     Running     0          81m
user-admin-86dc79f7c-tkg7h                          1/1     Running     0          80m
wa-proxy-79cbb8cfc5-gcg6t                           1/1     Running     0          80m
wml-5dd5dc4c98-j7wzf                                1/1     Running     0          80m

oc project $TM1_NAMESPACE
# expected output
NAME                              READY   STATUS      RESTARTS   AGE
evalservice-mnwqq                 1/1     Running     0          3h1m
scalingalgorithm-29926164-wpvcx   1/1     Running     0          12s
tm1web-g7dx7                      1/1     Running     0          3h2m
tm1webproxy-qwb8r                 1/1     Running     0          179m

oc project $TM1_NAMESPACE
# expected output after the database has been manually started. 
# in the list below, the pod is: tm1-i-dbq7epc47scs73bt86sg-d-dbq95q6dl2os739qj7j0-0-bc7f59grfb2
NAME                                                              READY   STATUS    RESTARTS       AGE
async-handler-7b95f89cc6-fwc5n                                    1/1     Running   0              3h2m
authorization-5499645497-kq98j                                    1/1     Running   4 (179m ago)   3h2m
batch-handler-856597f74f-npx2r                                    1/1     Running   0              3h2m
tm1-daemon-0                                                      1/1     Running   0              3h2m
tm1-daemon-1                                                      1/1     Running   0              3h2m
tm1-daemon-2                                                      1/1     Running   0              3h2m
tm1-gateway-0                                                     1/1     Running   0              3h2m
tm1-i-dbq7epc47scs73bt86sg-d-dbq95q6dl2os739qj7j0-0-bc7f59grfb2   1/1     Running   0              11m
```


# Troubleshooting

## Low memory in worker nodes

Set PAWorkspace/paw to scale_config: small. This is the setting that worked on cluster 1.

[Scale down memory](./tm1-scale-down-restore-dc2.md)

