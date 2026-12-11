set no-exit-message
set quiet
set default-list
set default-script

kubernetes_dir := justfile_dir() + '/kubernetes'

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

[group('bootstrap')]
apps CLUSTER:
        echo "Cluster bootstrapped — Flux will start syncing"
