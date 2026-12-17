#!/usr/bin/env bash
# Renders the Slack message of every stage in files/stages/ against a sample Application and checks
# that the result is valid JSON in the Slack Block Kit shape (attachments[].color + blocks[]).
# No cluster needed: Helm uses the same Go template engine and sprig functions as ArgoCD notifications.
#
#   ./tests/render-messages.sh            validate all stages, print a summary
#   ./tests/render-messages.sh -v         also print the rendered JSON
#   ./tests/render-messages.sh -v -n      same, but with an app that has no labels / annotations / operationState and no argocdUrl in the context
#   ./tests/render-messages.sh -v -a      same, but the sync was automated (no username), so "Deployed by" shows "automated"
#   ./tests/render-messages.sh -v -e      same, but no initiator was recorded (e.g. argocd --core), so "Deployed by" shows "n/a"
#
# Requires: helm, python3 with PyYAML.
set -euo pipefail

CHART_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERBOSE=0; BARE=0; AUTO=0; EMPTY=0
for a in "$@"; do case $a in -v) VERBOSE=1 ;; -n) BARE=1 ;; -a) AUTO=1 ;; -e) EMPTY=1 ;; esac; done

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/templates"
printf 'apiVersion: v2\nname: render-test\nversion: 0.0.1\n' > "$WORK/Chart.yaml"

python3 - "$CHART_DIR" "$WORK" "$BARE" "$AUTO" "$EMPTY" <<'EOF'
import sys, glob, os, json, re, yaml
chart, work, bare, auto, empty = sys.argv[1], sys.argv[2], sys.argv[3] == "1", sys.argv[4] == "1", sys.argv[5] == "1"

app = {
  "metadata": {"name": "manage.fyre-dev.acme-pr1",
               "labels": {"instance": "acme-pr1", "cluster": "fyre-dev", "masapp": "manage"},
               "annotations": {"mas.ibm.com/domain": "acme-pr1.apps.example.com", "mas.ibm.com/channel": "9.2.x-dev"}},
  "spec": {"project": "apps", "destination": {"namespace": "mas-acme-pr1-manage"}, "source": {"repoURL": "https://github.com/example/gitops.git"}},
  "status": {
    "operationState": {"phase": "Running", "operation": {"initiatedBy": {"username": "gaurav"}}},
  },
}
if auto:
    app["status"]["operationState"]["operation"]["initiatedBy"] = {"automated": True}
if empty:
    app["status"]["operationState"]["operation"]["initiatedBy"] = {}
if bare:
    app["metadata"]["labels"] = {}; app["metadata"].pop("annotations")
    app["status"].pop("operationState")
values = {"app": app, "context": {} if bare else {"argocdUrl": "https://argocd.example.com"}}
yaml.safe_dump(values, open(f"{work}/values.yaml", "w"))

for f in sorted(glob.glob(f"{chart}/files/stages/*.yaml")):
    stage = os.path.basename(f)[:-5]
    body = yaml.safe_load(open(f))["template"]
    body = yaml.safe_load(body)["webhook"]["slack"]["body"]
    # helm exposes values under .Values; wrap so the template can use .app / .context like ArgoCD does
    open(f"{work}/templates/{stage}.yaml", "w").write("{{- with .Values }}" + body + "{{- end }}")
EOF

fail=0
for t in "$WORK"/templates/*.yaml; do
  stage=$(basename "$t" .yaml)
  if ! out=$(helm template render-test "$WORK" -s "templates/$stage.yaml" 2>&1); then
    echo "FAIL  $stage: template error"; echo "$out" | sed 's/^/        /'; fail=1; continue
  fi
  python3 - "$stage" "$VERBOSE" "$out" <<'EOF' || fail=1
import sys, json, re
stage, verbose, out = sys.argv[1], sys.argv[2] == "1", sys.argv[3]
out = "\n".join(l for l in out.splitlines() if not l.startswith("# Source:") and l.strip() != "---")
try:
    j = json.loads(out)
except json.JSONDecodeError as e:
    print(f"FAIL  {stage}: rendered body is not valid JSON ({e})\n{out}"); sys.exit(1)
errs = []
atts = j.get("attachments") or []
if len(atts) != 1: errs.append("expected exactly one attachment")
else:
    a = atts[0]
    if not re.fullmatch(r"#[0-9A-Fa-f]{6}", a.get("color", "")): errs.append("bad/missing color")
    blocks = a.get("blocks") or []
    if not blocks: errs.append("no blocks")
    for i, b in enumerate(blocks):
        if b.get("type") != "section": errs.append(f"block {i}: type is not section")
        if not ("text" in b or "fields" in b): errs.append(f"block {i}: needs text or fields")
        for t in ([b["text"]] if "text" in b else []) + b.get("fields", []):
            if t.get("type") != "mrkdwn": errs.append(f"block {i}: text type is not mrkdwn")
            if len(t.get("text", "")) > 3000: errs.append(f"block {i}: text over 3000 chars")
        if len(b.get("fields", [])) > 10: errs.append(f"block {i}: more than 10 fields")
    if "<no value>" in out: errs.append("rendered '<no value>' (missing data)")
if errs:
    print(f"FAIL  {stage}: " + "; ".join(errs))
    if verbose: print(json.dumps(j, indent=2))
    sys.exit(1)
print(f"PASS  {stage}: color {atts[0]['color']}, {len(atts[0]['blocks'])} blocks")
if verbose: print(json.dumps(j, indent=2))
EOF
done
[ $fail -eq 0 ] && echo "ALL STAGES RENDER OK" || { echo "SOME STAGES FAILED"; exit 1; }
