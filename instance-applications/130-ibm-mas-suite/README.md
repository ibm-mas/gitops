MAS Core Platform
===============================================================================
Installs the `ibm-mas` operator and creates an instance of the `Suite`.

<!--docs-include-start-->
## Overview

## Overview

This chart installs the `ibm-mas` operator via an OLM Subscription and creates a `Suite` CR to provision a MAS instance. It also contains a pre-delete hook (`08-predelete-wait-for-configs_Job.yaml`) that ensures all suite config ArgoCD applications are fully deleted before Suite app resources are removed, and post-delete hook resources that allow config charts to force-remove config CR finalizers when entity managers are no longer running.

## Resources Created

| Resource Type | Resource Name | Namespace | Condition | Installed By |
|--------------|---------------|-----------|-----------|--------------|
| `ClusterIssuer` | IBM CIS cluster issuers | N/A (cluster-scoped) | When CIS integration is enabled | `application_admin_role` |
| `OperatorGroup` | IBM MAS operator group | MAS core namespace | Always | `application_admin_role` |
| `Secret` | Suite certificate and entitlement secrets, and the deployment notification webhook secrets (`<phase>-deploy-notify-secret`) | MAS core namespace | Always (webhook secrets only when `deployment_notifications.enabled` is `true` and `slack_webhook_url` is set) | `application_admin_role` |
| `Subscription` | IBM MAS operator subscription | MAS core namespace | Always | `application_admin_role` |
| `Suite` | MAS Suite CR | MAS core namespace | Always | `application_admin_role` |
| `NetworkPolicy` | Post-sync, post-delete and deployment notification (`<phase>-deploy-notify-np`) job network policies | MAS core namespace | When associated jobs are enabled, or `deployment_notifications.enabled` is `true` | `application_admin_role` |
| `ServiceAccount` | Post-sync, post-delete and deployment notification (`<phase>-deploy-notify-sa`) job service accounts | MAS core namespace | When associated jobs are enabled, or `deployment_notifications.enabled` is `true` | `application_admin_role` |
| `Role` | Post-sync and post-delete job roles | MAS core namespace | When associated jobs are enabled | `application_admin_role` |
| `RoleBinding` | Post-sync and post-delete job role bindings | MAS core namespace | When associated jobs are enabled | `application_admin_role` |
| `ClusterRole` | Pre-delete and deployment notification (`<phase>-deploy-notify-cr-<instance>`) hook job cluster roles | N/A (cluster-scoped) | When pre-delete hooks are enabled, or `deployment_notifications.enabled` is `true` | `application_admin_role` |
| `ClusterRoleBinding` | Pre-delete and deployment notification (`<phase>-deploy-notify-crb-<instance>`) hook job cluster role bindings | N/A (cluster-scoped) | When pre-delete hooks are enabled, or `deployment_notifications.enabled` is `true` | `application_admin_role` |
| `Job` | Post-sync suite configuration jobs and the deployment notification hook jobs (`<phase>-deploy-notify-job`, see [Deployment status Slack notifications](#deployment-status-slack-notifications)) | MAS core namespace | When associated jobs are enabled, or `deployment_notifications.enabled` is `true` | `application_admin_role` |
| `ConfigMap` | Suite helper and runtime configuration config maps | MAS core namespace | When associated jobs or certificate management features are enabled | `application_admin_role` |

## Configuration

This chart accepts the following configuration values in the ArgoCD Application values:

```yaml
ibm_mas_suite:
  cert_manager_namespace: string
  ibm_entitlement_key: string (secret reference)
  domain: string
  mas_feature_usage: string
  mas_deployment_progression: string
  mas_usability_metrics: string
  
  # DNS Configuration (optional)
  dns_provider: string
  mas_workspace_id: string
  mas_config_dir: string
  mas_domain: string
  ocp_cluster_domain: string
  
  # CIS Configuration (optional, when dns_provider is 'cis')
  cis_mas_domain: string
  cis_subdomain: string
  cis_email: string
  cis_crn: string
  cis_apikey: string (secret reference)
  cis_enhanced_security: string
  cis_proxy: string
  cis_waf: string
  cis_service_name: string
  update_dns_entries: string
  delete_wildcards: string
  override_edge_certs: string
  
  # Operator Configuration
  mas_channel: string
  mas_install_plan: string
  icr_cp: string
  icr_cp_open: string
  
  # Certificate Management
  mas_manual_cert_mgmt: boolean
  routing_mode: string (optional)
  ingress_controller_name: string (optional)
  
  # Annotations and Labels (optional)
  mas_annotations:
    key: value
  mas_labels:
    key: value
  mas_image_tags:
    key: value
  
  # Manual Certificates (optional)
  ca_cert: string
  tls_cert: string
  tls_key: string
  manual_certs:
    key: value
  
  # Pod Templates (optional)
  mas_pod_templates:
    key: value
  
  # OIDC Configuration (optional)
  oidc:
    key: value
  
  # Additional Configuration (optional)
  allow_list: string
  suite_spec_additional_properties:
    key: value
  suite_spec_settings_additional_properties:
    key: value
  internal_certificate_authority: string
  welcome_message: string (multiline)
```

**Note**: Values marked with "(secret reference)" should use the format `<path:secrets/path:key>` to reference secrets stored in the Secrets Vault.

## Deployment status Slack notifications

When `deployment_notifications.enabled` is `true` (set in the instance's `ibm-mas-instance-base.yaml`, passed through by the instance root), the chart renders three sets of hooks in the MAS core namespace for every sync of the suite Application:

| Hook | Job | Message state | Colour |
|------|-----|---------------|--------|
| PreSync | `presync-deploy-notify-job` | `Deployment Started` | green |
| PostSync | `postsync-deploy-notify-job` | `Deployment Completed` | green |
| SyncFail | `syncfail-deploy-notify-job` | `Deployment Failed` (the failure reason is written to the Job log) | red |

Each Job posts the standard deployment update message of `SlackUtil.postDeploymentUpdate` (python-devops, `mas-devops-notify-slack --action deployment-update`). The Jobs require a CLI image that contains `mas-devops-notify-slack --action deployment-update` (python-devops PR #559, MASCORE-21754). On older CLI images they log a warning and skip the notification. The Jobs never fail the sync.

**Deployed by** is the ArgoCD user that started the sync (`operation.initiatedBy.username` of the `suite.<cluster>.<instance>` Application in the ArgoCD namespace, falling back to the `instance.<cluster>.<instance>` Application when the suite sync was automated). If the optional ConfigMap `deployment-notifications-users` in the ArgoCD namespace has a `users.json` key mapping that user to a Slack ID, the person is @-mentioned, otherwise the plain username is shown. For automated syncs (no user) the optional `sre_slack_handle` value is used, and if it is empty the message shows "Automated sync (ArgoCD)".

The Slack incoming-webhook URL is never a plain value in git. Either set `slack_webhook_url` (an AVP reference, passed from `notifications.slack_webhook_url` of the instance root) so the chart creates the hook Secrets, or create a Secret in the MAS core namespace yourself:

```bash
oc create secret generic deployment-notifications-slack -n mas-<instance>-core --from-literal=webhook-url='<slack webhook url>'
```

```yaml
deployment_notifications:
  enabled: boolean
  sre_slack_handle: string (optional)
  users_configmap_name: string (optional)
  console_url: string (optional)
  argocd_url: string (optional)
  webhook_secret_name: string (optional)
  webhook_secret_key: string (optional)
  timeout_seconds: number (optional)
  run_as_user: number (optional)
slack_webhook_url: string (secret reference, optional)
```

| Value Path | Description | Default |
|------------|-------------|---------|
| `deployment_notifications.enabled` | Enable the notification hooks | `false` |
| `deployment_notifications.sre_slack_handle` | Optional Slack ID to @-mention as "Deployed by" for syncs that have no ArgoCD user (automated syncs) | `""` |
| `deployment_notifications.users_configmap_name` | ConfigMap in the ArgoCD namespace mapping ArgoCD usernames to Slack IDs (key `users.json`) | `deployment-notifications-users` |
| `deployment_notifications.console_url` | Console URL shown in the message | `https://admin.<mas_domain>` |
| `deployment_notifications.argocd_url` | ArgoCD URL shown in the message | `https://<route openshift-gitops-server host>` |
| `deployment_notifications.webhook_secret_name` | Existing Secret in the MAS core namespace holding the webhook URL (ignored when `slack_webhook_url` is set) | `deployment-notifications-slack` |
| `deployment_notifications.webhook_secret_key` | Key within that Secret (ignored when `slack_webhook_url` is set) | `webhook-url` |
| `deployment_notifications.timeout_seconds` | Job `activeDeadlineSeconds` (includes the CLI image pull time) | `600` |
| `deployment_notifications.run_as_user` | Numeric UID for the Job. Leave unset on OpenShift (the SCC assigns one); required on plain Kubernetes because the CLI image's default user is the non-numeric `root` | unset |
| `slack_webhook_url` | AVP reference to the Slack webhook URL; when set, the hook Secrets are created from it | unset |

## Base Instance Values

This chart inherits common instance configuration values. The most frequently used base values are:

```yaml
account:
  id: string                    # Account identifier
  name: string                  # Account name

region:
  id: string                    # Region identifier
  name: string                  # Region name

cluster:
  id: string                    # Cluster identifier
  name: string                  # Cluster name

instance:
  id: string                    # MAS instance identifier

sm:                             # Secrets Manager configuration
  aws_secret_region: string
  aws_access_key_id: string (secret reference)
  aws_secret_access_key: string (secret reference)
```

For complete documentation of all base instance values including optional fields like `custom_labels`, `argocluster_instance`, `application_admin_service_account`, `mas_wipe_mongo_data`, `allow_list`, `additional_vpn`, `application_configuration`, `use_postdelete_hooks`, `additional_resources`, `extensions`, `enhanced_dr`, and `cli_image_repo`, see the [Instance Base Values Reference](../../docs/reference/instance-base-values.md).

## Examples

### Basic MAS Suite installation

```yaml
# suite-params.yaml
merge-key: "production/us-east-1/inst1"
ibm_mas_suite:
  domain: "inst1.example.com"
  mas_channel: "9.x"
  mas_install_plan: "Automatic"
  icr_cp: "cp.icr.io"
  icr_cp_open: "icr.io"
```
