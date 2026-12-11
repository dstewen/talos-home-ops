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
[doc('Bootstrap K8s apps for cluster [CLUSTER=utility]')]
[group('bootstrap')]
apps CLUSTER:
        bash -c '
            set -euo pipefail
            JUSTDIR="${0}"
            CLUSTER="{{CLUSTER}}"
            KUBECONFIG="${JUSTDIR}/talos/topf/{{CLUSTER}}/kubeconfig"
            echo "=== Deploying apps for cluster: {{CLUSTER}} ==="
            echo "Kubeconfig: ${KUBECONFIG}"
            echo ""
            
            APPS_DIR="${JUSTDIR}/kubernetes/apps/{{CLUSTER}}"
            
            # Step 1: Deploy flux-system (operator + instance + addons)
            echo "=== 1. Flux operator + instance ==="
            kubectl apply -k "${APPS_DIR}/flux-system/" --kubeconfig "${KUBECONFIG}" 2>&1 || true
            
            # Step 2: Deploy all other app directories
            echo ""
            echo "=== 2. App namespaces + resources ==="
            for dir in "${APPS_DIR}"/*/; do
                basename=$(basename "${dir}")
                # Skip flux-system (already deployed)
                if [ "${basename}" = "flux-system" ]; then
                    continue
                fi
                if [ -f "${dir}kustomization.yaml" ]; then
                    echo "  Deploying: ${basename}"
                    kubectl apply -k "${dir}" --kubeconfig "${KUBECONFIG}" 2>&1 || true
                fi
            done
            
            echo ""
            echo "=== Complete ==="
            echo "Flux will sync the rest. Check status:"
            echo "  flux get ks --all-namespaces --context {{CLUSTER}}"
        ' "{{ justfile_dir() }}"
