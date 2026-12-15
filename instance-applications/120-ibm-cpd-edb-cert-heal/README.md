IBM CPD EDB Cert Heal
===============================================================================
Instantiated by the [`120-ibm-cpd-edb-cert-heal-app.yaml`](https://github.com/ibm-mas/gitops/tree/main/root-applications/ibm-mas-instance-root/templates/120-ibm-cpd-edb-cert-heal-app.yaml) root application.

<!--docs-include-start-->
## Overview

This chart heals the EDB Postgres clusters that CPD services such as Analytics Engine (Spark) and Common Core Services (CCS) create in the CPD instance namespace. It is used for CPD 5.4.0 and above.

The Cloud Pak Foundational Services CA (`cs-ca-certificate`) can be reissued by cert-manager after those clusters already received their server and client certificates. The EDB operator then reports `x509: certificate signed by unknown authority` in the `status.phaseReason` of the `Cluster`, the cluster never reaches a healthy state and the service that owns it (for example the Spark control plane) never becomes ready.

The chart is rendered for every CPD 5.4.0 installation, because Helm cannot see the previously installed version. The Job only does work on an **upgrade from 5.3.x**: the `cpd-upg-cleanup` Job of the [`110-ibm-cp4d-operators`](../110-ibm-cp4d-operators/README.md) chart finds the legacy OLM Subscriptions of 5.3.x (or an already existing `lite-cr` ZenService) and records that in the ConfigMap `cpd-540-upgrade-marker` in the CPD instance namespace. On a fresh 5.4.0 install the ConfigMap does not exist and the Job exits immediately.

The Job runs at sync-wave 120, next to the CPD services. It cannot run after them because the services only become Healthy once their EDB clusters are healthy. It:

1. Exits successfully if `cpd-540-upgrade-marker` does not exist (not an upgrade) and no EDB `Cluster` reports an unknown authority. A cluster that already reports it is healed even without the marker, because this Job runs once per sync and may run before `cpd-upg-cleanup` has written the marker.
2. Waits for the `zen-ca-cert-secret` CA to be published in the CPD instance namespace.
3. Looks for EDB `Cluster` resources that report an unknown authority.
4. For each of them, deletes the cert-manager issued TLS secrets of the same CPD add-on (`icpdsupport/addOnId` label, issuer `zen-tls-issuer`) whose certificate no longer verifies against the current CA. cert-manager reissues them from their `Certificate` resources.
5. Annotates the `Cluster` so that the EDB operator reconciles it and picks up the new certificates.
6. Finishes once EDB clusters exist and none of them reports an unknown authority for 10 consecutive checks (5 minutes). It fails after 60 minutes if a cluster is still affected.

Secrets whose certificate still verifies against the current CA are never deleted, and the Job does nothing on a healthy cluster.

### Stuck PersistentVolumeClaims

A second Job, `cpd-stuck-pvc-heal`, handles a PersistentVolumeClaim that is stuck in `Terminating`, for example `cc-home-pvc` after the `CCS` custom resource was deleted and reinstalled. A claim that is being deleted is only removed once no pod references it (`kubernetes.io/pvc-protection`). Finished pods of Jobs owned by other operators (such as `NotebookRuntime` or `WmlBase`) keep referencing the claim, and the pod of the new CCS install stays `Pending` because it cannot be scheduled on a claim that is being deleted. The operator then waits forever for that pod.

The Job:

1. Finds PVCs in the CPD instance namespace that have been terminating for more than 5 minutes.
2. Deletes the pods that reference such a claim and can no longer use it: pods in `Succeeded` or `Failed` phase, and `Pending` pods that were never scheduled. The owning Job or operator recreates a pending pod against the new claim.
3. Never deletes a `Running` pod. It logs it and leaves it alone.
4. Finishes once no claim has been stuck for 10 consecutive checks (5 minutes). It fails after 60 minutes if a claim is still stuck.

It does nothing when no PVC is stuck.

## Examples

### Minimal configuration

```yaml
merge-key: "my-account/my-cluster"
ibm_cp4d:
  cpd_product_version: "5.4.0"
```

## Resources Created

| Resource Type | Resource Name | Namespace | Condition | Installed By |
|--------------|---------------|-----------|-----------|--------------|
| `ServiceAccount` | `cpd-edb-cert-heal-sa` | CP4D operators namespace | CPD 5.4.0 and above | `cluster_admin_role` |
| `Role` | `cpd-edb-cert-heal-role` | CP4D instance namespace | CPD 5.4.0 and above | `cluster_admin_role` |
| `RoleBinding` | `cpd-edb-cert-heal-rb` | CP4D instance namespace | CPD 5.4.0 and above | `cluster_admin_role` |
| `Job` | `cpd-edb-cert-heal-*` | CP4D operators namespace | CPD 5.4.0 and above | `cluster_admin_role` |
| `Job` | `cpd-stuck-pvc-heal-*` | CP4D operators namespace | CPD 5.4.0 and above | `cluster_admin_role` |

## Configuration

This chart accepts the following configuration values in the ArgoCD Application values:

```yaml
cpd_instance_namespace: string
cpd_operators_namespace: string
cli_image_repo: string

custom_labels:
  key: value
```

**Note**: This chart does not use a top-level key wrapper.

### Key behaviors

- Rendered only for CPD 5.4.0 and above (the root application is gated on the CPD version), but acts only on an upgrade from 5.3.x (marker ConfigMap `cpd-540-upgrade-marker`).
- Only deletes secrets that carry a cert-manager certificate annotation, were issued by `zen-tls-issuer`, belong to the add-on of an affected cluster and fail verification against the current CA.
- Uses a namespaced Role in the CPD instance namespace limited to secrets, EDB `Cluster` resources, reading the marker ConfigMap, reading PVCs and deleting pods.
- `cpd-stuck-pvc-heal` only deletes finished or never-scheduled pods that reference a PVC stuck in `Terminating`; it never deletes a running pod.
- Uses a hashed Job name so ArgoCD can recreate the Job when immutable Job inputs change.

## Base Instance Values

This chart inherits common instance configuration values. The most frequently used base values are:

```yaml
account:
  id: string                    # Account identifier

region:
  id: string                    # Region identifier

cluster:
  id: string                    # Cluster identifier
  url: string                   # OpenShift cluster API URL

instance:
  id: string                    # MAS instance identifier
```

For complete documentation of all base instance values including optional fields like `custom_labels`, `devops`, `cli_image_repo`, `mas_wipe_mongo_data`, and ArgoCD-specific settings, see the [Instance Base Values Reference](../../docs/reference/instance-base-values.md).
