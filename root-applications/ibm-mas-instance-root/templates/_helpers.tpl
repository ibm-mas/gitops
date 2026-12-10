{{- /*
Returns the ArgoCD sync-wave for one step of a MAS application's "block".

Each MAS application is deployed as a contiguous block, in this order:
  pdb     -> primary Db2 database (non-sdb instance)
  jdbc    -> in-cluster Db2 JDBC config (JdbcCfg) of the app, so it exists before the app install
  install -> MAS application install
  config  -> MAS application workspace config (e.g. ManageWorkspace)
  sdb     -> standby Db2 database (sdb instance)
Blocks are ordered: manage, facilities, monitor/iot, health, assist, visualinspection, optimizer, predict.
Addons config (551) and RBAC / post-sync jobs (600) run after all blocks.

Block base waves (pdb = base, jdbc = base+1, install = base+2, config = base+3, sdb = base+4):
  manage 500 (its pdb stays at 120 so it is ready ahead of the suite and workspaces),
  facilities 505, monitor/iot 510 then 515, health 520, assist 525, visualinspection 530,
  optimizer 535, predict 540

Monitor/iot keep the channel-aware order used on main: when the Monitor or IoT channel is >= 9.2,
Monitor goes first (510) and IoT second (515), otherwise IoT first (510) and Monitor second (515).

Arguments (dict): root = chart root context ($), app = mas app id, step = pdb|jdbc|install|config|sdb
For an app without a block: pdb returns 120, sdb returns 549 and jdbc/install/config return nothing.
*/}}
{{- define "ibm-mas-instance-root.syncwave" -}}
{{- $app := .app | default "" -}}
{{- $monitorFirst := false -}}
{{- range $cfg := list .root.Values.ibm_suite_app_monitor_install .root.Values.ibm_suite_app_iot_install -}}
  {{- if and $cfg $cfg.mas_app_channel -}}
    {{- $version := regexFind `^[0-9]+\.[0-9]+` ($cfg.mas_app_channel | toString) -}}
    {{- if $version -}}
      {{- $parts := splitList "." $version -}}
      {{- $major := index $parts 0 | int -}}
      {{- $minor := index $parts 1 | int -}}
      {{- if or (gt $major 9) (and (eq $major 9) (ge $minor 2)) -}}
        {{- $monitorFirst = true -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- $bases := dict "manage" 500 "facilities" 505 "health" 520 "assist" 525 "visualinspection" 530 "optimizer" 535 "predict" 540 -}}
{{- if $monitorFirst -}}
  {{- $_ := set $bases "monitor" 510 -}}
  {{- $_ := set $bases "iot" 515 -}}
{{- else -}}
  {{- $_ := set $bases "iot" 510 -}}
  {{- $_ := set $bases "monitor" 515 -}}
{{- end -}}
{{- $offsets := dict "pdb" 0 "jdbc" 1 "install" 2 "config" 3 "sdb" 4 -}}
{{- if and (eq $app "manage") (eq .step "pdb") -}}
120
{{- else if hasKey $bases $app -}}
{{ add (get $bases $app) (get $offsets .step) }}
{{- else if eq .step "pdb" -}}
120
{{- else if eq .step "sdb" -}}
549
{{- end -}}
{{- end -}}

{{- /*
Subscriptions to the custom failure -> recovered -> success ArgoCD notification triggers
(on-custom-status, on-custom-status-recovered, on-custom-status-success). The triggers, templates
and the "slack" service are defined in the default-notifications-configuration NotificationsConfiguration
of the ArgoCD instance (rendered by the operator into argocd-notifications-cm).
Currently included only by the Maximo Manage (EAM) Applications (500 install and the 510-550 workspace config for manage).
Include this inside the "notifications.slack_channel_id" guard of an Application's annotations.
Also sets the per-instance annotations the Slack messages read (mas.ibm.com/domain and mas.ibm.com/channel),
using the same sources as the deployment update hook (000-presync-deployment-started-slack.yaml); an annotation is omitted when its value is empty.

Arguments: the chart root context ($)
*/}}
{{- define "ibm-mas-instance-root.custom-status-notifications" -}}
notifications.argoproj.io/subscribe.on-custom-status.slack: {{ .Values.notifications.slack_channel_id }}
notifications.argoproj.io/subscribe.on-custom-status-recovered.slack: {{ .Values.notifications.slack_channel_id }}
notifications.argoproj.io/subscribe.on-custom-status-success.slack: {{ .Values.notifications.slack_channel_id }}
{{- $suite := .Values.ibm_mas_suite | default dict }}
{{- $domain := $suite.mas_domain | default $suite.domain | default "" }}
{{- if $domain }}
mas.ibm.com/domain: {{ $domain | quote }}
{{- end }}
{{- if $suite.mas_channel }}
mas.ibm.com/channel: {{ $suite.mas_channel | quote }}
{{- end }}
{{- end }}

{{- /*
Annotations that make an Application send the "Deployment Started" Slack message when its sync starts.
The message is defined by the on-sync-running trigger and sync-running template of the ArgoCD notifications
configuration (cluster-applications/000-argocd-notifications) and is delivered through its "slack" webhook service,
so the Application only needs notifications.slack_channel_id or notifications.slack_webhook_url to be set (the webhook itself is the
slack-webhook-url key of argocd-notifications-secret, added by the cluster root from slack_webhook_url or created by hand); the URL is not used in the Application.
The mas.ibm.com/domain and mas.ibm.com/channel annotations fill the Domain and Channel fields of the message.

Arguments: a dict with "root" (the chart root context $) and "meta" (true to also set the domain and channel annotations;
false when the Application already gets them from ibm-mas-instance-root.custom-status-notifications, to avoid duplicate keys)
*/}}
{{- define "ibm-mas-instance-root.deployment-started-notifications" -}}
{{- $root := .root }}
{{- if and $root.Values.notifications (or $root.Values.notifications.slack_webhook_url $root.Values.notifications.slack_channel_id) }}
notifications.argoproj.io/subscribe.on-sync-running.slack: slack
{{- if .meta }}
{{- $suite := $root.Values.ibm_mas_suite | default dict }}
{{- $domain := $suite.mas_domain | default $suite.domain | default "" }}
{{- if $domain }}
mas.ibm.com/domain: {{ $domain | quote }}
{{- end }}
{{- if $suite.mas_channel }}
mas.ibm.com/channel: {{ $suite.mas_channel | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
