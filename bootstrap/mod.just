set no-exit-message
set quiet
set default-list
set default-script

# === Full cluster bootstrap (per-cluster) ===
# Ported from joryirving/home-ops: task cluster
# Runs: nodes → k8s → kubeconfig → flux → base → done
[doc('Bootstrap full Talos & Kubernetes cluster end-to-end')]
[group('bootstrap')]
bootstrap CLUSTER:
	@bash -c '
		set -euo pipefail
		JUSTDIR="${0}"
		CLUSTER="{{CLUSTER}}"
		VAULT="${VAULT:-Kubernetes}"
		export CLUSTER
		export VAULT
		TALOS_DIR="${JUSTDIR}/talos/topf/{{CLUSTER}}"
		KUBECONFIG="${TALOS_DIR}/kubeconfig"

		echo "=== Bootstrap {{CLUSTER}} ==="
		echo ""

		# Precondition checks
		for cmd in minijinja-cli op talosctl kubectl yq; do
			if ! command -v "$cmd" &> /dev/null; then
				echo "ERROR: required command \"$cmd\" not found in PATH"
				exit 1
			fi
		done

		# Step 1: Generate Talos secrets & apply cluster config
		echo "=== Step 1: Talos cluster config ==="
		op run --env-file="${JUSTDIR}/.justfiles/talos/op.env" --no-masking -- \
		  envsubst < "${JUSTDIR}/.justfiles/talos/talsecret.yaml" > /dev/null
		topf apply --auto-bootstrap --confirm=false
		topf talosconfig > "${TALOS_DIR}/talosconfig"
		topf kubeconfig --validity 8760h > "${KUBECONFIG}"
		echo ""

		# Step 2: Wait for Kubernetes API
		echo "=== Step 2: Waiting for Kubernetes API ==="
		for i in $(seq 1 60); do
			if kubectl --kubeconfig "${KUBECONFIG}" get nodes 2>/dev/null; then
				break
			fi
			if [ "$i" -eq 60 ]; then
				echo "ERROR: Kubernetes API not ready after 5 minutes"
				exit 1
			fi
			sleep 5
		done

		# Wait for nodes to register
		echo "Waiting for nodes to register..."
		until kubectl --kubeconfig "${KUBECONFIG}" get nodes --no-headers 2>/dev/null | grep -q .; do
			sleep 5
		done
		echo "Nodes registered."
		echo ""

		# Step 3: Bootstrap Flux
		echo "=== Step 3: Bootstrap Flux ==="
		kubectl --kubeconfig "${KUBECONFIG}" apply -k "${JUSTDIR}/kubernetes/apps/{{CLUSTER}}/flux-system"
		echo ""

		# Step 4: Wait for Flux to be ready
		echo "=== Step 4: Waiting for Flux ==="
		for i in $(seq 1 30); do
			if kubectl --kubeconfig "${KUBECONFIG}" -n flux-system get deployment flux-controller &>/dev/null; then
				break
			fi
			if [ "$i" -eq 30 ]; then
				echo "ERROR: Flux controller not ready"
				exit 1
			fi
			sleep 5
		done
		echo "Flux ready."
		echo ""

		# Step 5: Apply namespaces + secrets + CRDs
		echo "=== Step 5: Namespaces + Secrets + CRDs ==="

		# Namespaces + non-TLS secrets
		minijinja-cli -D CLUSTER="{{CLUSTER}}" \
		  "${JUSTDIR}/bootstrap/minijinja-secrets/secrets.yml" \
		  | op inject \
		  | kubectl --kubeconfig "${KUBECONFIG}" apply --server-side --force-conflicts --filename -

		# TLS secret
		tmpdir=$(mktemp -d)
		trap "rm -rf $tmpdir" EXIT
		op read "op://${VAULT}/davidstewen-com-tls/tls.crt" > "$tmpdir/tls.crt"
		op read "op://${VAULT}/davidstewen-com-tls/tls.key" > "$tmpdir/tls.key"
		kubectl --kubeconfig "${KUBECONFIG}" create secret tls davidstewen-com-tls \
		  --cert="$tmpdir/tls.crt" \
		  --key="$tmpdir/tls.key" \
		  -n network --dry-run=client -o yaml \
		  | kubectl --kubeconfig "${KUBECONFIG}" apply --server-side --force-conflicts --validate=false -f -

		# CRDs
		CLUSTER="{{CLUSTER}}" helmfile --file "${JUSTDIR}/bootstrap/helmfile/crds.yaml" template \
		  | yq ea -r -e "select(.kind == \"CustomResourceDefinition\")" \
		  | kubectl --kubeconfig "${KUBECONFIG}" apply --server-side --field-manager bootstrap --force-conflicts --filename -

		echo ""

		# Step 6: Done — Flux takes over
		echo "=== Step 6: Flux is now reconciling ==="
		echo ""
		echo "Bootstrap complete. Flux will deploy all apps from kubernetes/apps/{{CLUSTER}}/."
		echo "Monitor with: kubectl --kubeconfig ${KUBECONFIG} get pods -A -w"
	' "{{ justfile_dir() }}"
