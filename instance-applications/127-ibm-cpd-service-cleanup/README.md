IBM CPD Service Cleanup
===============================================================================
Instantiated by the [`127-ibm-cpd-service-cleanup-app.yaml`](https://github.com/ibm-mas/gitops/tree/main/root-applications/ibm-mas-instance-root/templates/127-ibm-cpd-service-cleanup-app.yaml) root application.

<!--docs-include-start-->
## Overview

This chart owns only a `PreDelete` hook. When its Application is deleted, the hook removes the CPD service CRs and clears any finalizers that are stuck on them. It applies to every CPD version.

The CPD service applications (WSL, WML, Spark, SPSS, Cognos) are separate ArgoCD Applications from `cp4d`. When one is deleted, its operator can be removed while its CR still carries a finalizer that only that operator can clear. The CR then stays in `Terminating` and blocks the deprovision. The `cp4d` PreDelete hook cannot prevent this, because `cp4d` is deleted after the service applications.

The Application uses sync wave `127`, above every service application (`115` to `126`), so that it is intended to be deleted before them and the hook runs while the operators still exist.

## Examples

### Minimal configuration

This chart is created automatically for any instance that has `ibm_cp4d` configured. It needs no values of its own:

```yaml
merge-key: "my-account/my-cluster/my-instance"
ibm_cp4d:
  cpd_instance_namespace: "ibm-cpd-inst1-instance"
```

## Resources Created

All resources are `PreDelete` hooks and are removed when the hook finishes.

| Resource Type | Resource Name | Namespace | Condition | Installed By |
|--------------|---------------|-----------|-----------|--------------|
| `ServiceAccount` | `cpd-svc-cleanup-sa` | `mas-<instance>-syncres` | Always | `cluster_admin_role` |
| `Role` | `cpd-svc-cleanup-r` | CPD instance namespace | Always | `cluster_admin_role` |
| `RoleBinding` | `cpd-svc-cleanup-r` | CPD instance namespace | Always | `cluster_admin_role` |
| `Job` | `cpd-service-cr-finalizer-cleanup` | `mas-<instance>-syncres` | Always | `cluster_admin_role` |

## Configuration

This chart accepts the following configuration values in the ArgoCD Application values:

```yaml
instance_id: string
cpd_instance_namespace: string
cli_image_repo: string

custom_labels:
  key: value
```

**Note**: This chart does not use a top-level key wrapper.

### Key behaviors

- Deletes these kinds in the CPD instance namespace, leaf CRs first: `NotebookRuntime`, `CAService`, `SPSS`, `WmlBase`, `AnalyticsEngine`, `WS`, `DataRefinery`, `CCS`, `Canvasbase`.
- Waits up to 2 minutes for the operators to remove them, then removes the finalizers of anything still present.
- Does not delete ZenExtensions, Zen, Ibmcpd, common services or the CPD namespaces. The `cp4d` PreDelete hook handles those.
- Runs in the instance syncres namespace, which this chart never deletes.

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
