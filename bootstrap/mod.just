set no-exit-message
set quiet
set default-list
set default-script

kubernetes_dir := justfile_dir() + '/kubernetes'

# === Talos bootstrap (per-cluster) ===
[doc('Bootstrap Talos cluster')]
[group('bootstrap')]
talos CLUSTER:
        bash -c '
            set -euo pipefail
            JUSTDIR="${0}"
            CLUSTER="{{CLUSTER}}"
            VAULT="${VAULT:-Kubernetes}"
            export CLUSTER
            export VAULT
            cd "${JUSTDIR}/talos/topf/{{CLUSTER}}"
            op run --env-file="${JUSTDIR}/.justfiles/talos/op.env" --no-masking -- \
              envsubst < "${JUSTDIR}/.justfiles/talos/talsecret.yaml" > /dev/null
            topf apply --auto-bootstrap --confirm=false
            topf talosconfig > talosconfig
            topf kubeconfig --validity 8760h > kubeconfig
        ' "{{ justfile_dir() }}"

# === Apps bootstrap (per-cluster) ===
# Uses the Jory Irving pattern: minijinja + op inject for secrets,
# helmfile for CRDs + core apps, then Flux takes over.
# Precondition: minijinja-cli, op (1Password CLI), helmfile, kubectl must be installed.
[doc('Bootstrap K8s apps via helmfile (Jory Irving pattern)')]
[group('bootstrap')]
apps CLUSTER:
        bash -c '
            set -euo pipefail
            JUSTDIR="${0}"
            CLUSTER="{{CLUSTER}}"
            VAULT="${VAULT:-Kubernetes}"
            KUBECONFIG="${JUSTDIR}/talos/topf/{{CLUSTER}}/kubeconfig"
            
            echo "=== Bootstrap apps for cluster: {{CLUSTER}} ==="
            echo "Kubeconfig: ${KUBECONFIG}"
            echo ""
            
            # Precondition checks
            for cmd in minijinja-cli op helmfile kubectl; do
                if ! command -v "$cmd" &> /dev/null; then
                    echo "ERROR: required command \"$cmd\" not found in PATH"
                    exit 1
                fi
            done
            
            # Phase 1: Namespaces + Secrets (minijinja template + 1Password injection)
            echo "=== Phase 1a: Namespaces + Non-TLS Secrets ==="
            minijinja-cli -D CLUSTER="{{CLUSTER}}" \
              "${JUSTDIR}/bootstrap/minijinja-secrets/secrets.yml" \
              | op inject \
              | kubectl --kubeconfig "${KUBECONFIG}" apply --server-side --force-conflicts --filename -
            echo ""

            # Phase 1b: TLS Secret (use kubectl create secret tls to avoid PEM content YAML parsing issues)
            echo "=== Phase 1b: TLS Secrets ==="
            kubectl --kubeconfig "${KUBECONFIG}" create secret tls davidstewen-com-tls \
              --cert=<(op read "op://${VAULT}/davidstewen-com-tls/tls.crt") \
              --key=<(op read "op://${VAULT}/davidstewen-com-tls/tls.key") \
              -n network --dry-run=client -o yaml \
              | kubectl --kubeconfig "${KUBECONFIG}" apply --server-side --force-conflicts --validate=false -f -
            echo ""
            
            # Phase 2: CRDs (helmfile render only, extract CRDs, apply)
            echo "=== Phase 2: CRDs ==="
            YQ_FILTER=$'\x27select(.kind == "CustomResourceDefinition")\x27'
            CLUSTER="{{CLUSTER}}" helmfile --file "${JUSTDIR}/bootstrap/helmfile/crds.yaml" template \
              | yq ea -r -e "$YQ_FILTER" \
              | kubectl --kubeconfig "${KUBECONFIG}" apply --server-side --field-manager=bootstrap --force-conflicts --filename -
            echo ""
            
            # Phase 3: Core Apps (helmfile sync)
            echo "=== Phase 3: Core Apps ==="
            CLUSTER="{{CLUSTER}}" CLUSTER_APPS="${JUSTDIR}/kubernetes/apps/{{CLUSTER}}" \
              helmfile --kube-context "{{CLUSTER}}" \
              --file "${JUSTDIR}/bootstrap/helmfile/apps.yaml" sync --hide-notes
            echo ""
            
            echo "=== Bootstrap Complete ==="
            echo "Flux will now reconcile all remaining apps from Git."
            echo "Check status: flux get ks --all-namespaces --context {{CLUSTER}}"
        ' "{{ justfile_dir() }}"
