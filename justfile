set quiet
set minimum-version := '1.55.1'
set default-list
set default-script
set shell := ['bash', '-euo', 'pipefail', '-c']
set script-interpreter := ['bash', '-euo', 'pipefail']

# === Bootstrap (ported from joryirving/home-ops .taskfiles/bootstrap/Taskfile.yaml) ===
# All bootstrap recipes are inlined here so 'just bootstrap utility' works.

[doc('Bootstrap a Talos & Kubernetes cluster end-to-end [CLUSTER=main]')]
[group('bootstrap')]
bootstrap CLUSTER:
	@bash -c '
		set -euo pipefail
		CLUSTER="{{CLUSTER}}"
		for cmd in op kubectl helmfile minijinja-cli talosctl yq; do
			if ! command -v "$cmd" >/dev/null 2>&1; then
				echo "ERROR: required command \"$cmd\" not found in PATH" >&2
				exit 1
			fi
		done
		if ! test -d "bootstrap/helmfile"; then
			echo "ERROR: bootstrap/helmfile not found" >&2
			exit 1
		fi
		if ! test -d "bootstrap/kustomize"; then
			echo "ERROR: bootstrap/kustomize not found" >&2
			exit 1
		fi
		just bootstrap.nodes "${CLUSTER}"
		just bootstrap.k8s "${CLUSTER}"
		just bootstrap.kubeconfig "${CLUSTER}"
		just bootstrap.base "${CLUSTER}"
		just bootstrap.apps "${CLUSTER}"
	'

# Apply Talos configuration to all nodes
[doc('Apply Talos configuration to all nodes')]
[group('bootstrap')]
nodes CLUSTER:
	TALOS_DIR="talos/topf/{{CLUSTER}}"
	NODES=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" config info --output yaml | yq -r '.nodes | join(" ")')
	for ITEM in ${NODES}; do
		if ! out=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" --nodes "${ITEM}" apply-config --insecure 2>&1); then
			if echo "${out}" | grep -q "certificate required"; then
				echo "Talos already configured, skipping ${ITEM}"
			else
				echo "${out}" && exit 1
			fi
		fi
	done

# Bootstrap Kubernetes via Talos
[doc('Bootstrap Kubernetes via Talos')]
[group('bootstrap')]
k8s CLUSTER:
	TALOS_DIR="talos/topf/{{CLUSTER}}"
	CONTROLLER=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" config info --output yaml | yq -r '.endpoints[0]')
	until out=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" --nodes "${CONTROLLER}" bootstrap 2>&1 || true) && echo "${out}" | grep -q "AlreadyExists"; do
		echo "Kubernetes bootstrap in progress, retrying in 5s..."
		sleep 5
	done

# Fetch kubeconfig from the cluster
[doc('Fetch kubeconfig from the cluster')]
[group('bootstrap')]
kubeconfig CLUSTER:
	TALOS_DIR="talos/topf/{{CLUSTER}}"
	KUBECONFIG_DIR="kubernetes/clusters/{{CLUSTER}}"
	CONTROLLER=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" config info --output yaml | yq -r '.endpoints[0]')
	talosctl --talosconfig "${TALOS_DIR}/talosconfig" kubeconfig --nodes "${CONTROLLER}" -f --force-context-name "{{CLUSTER}}" "${KUBECONFIG_DIR}"

# Apply base manifests (namespaces + secrets + CRDs)
[doc('Apply base manifests (namespaces + secrets + CRDs)')]
[group('bootstrap')]
base CLUSTER:
	# Wait for nodes to register
	until kubectl --context "{{CLUSTER}}" get nodes --no-headers 2>/dev/null | grep -q .; do
		echo "Waiting for nodes to register..."
		sleep 5
	done

	# Namespaces + secrets (templated + op inject)
	minijinja-cli "bootstrap/kustomize/secrets.yaml.tpl" --cl-arg CLUSTER="{{CLUSTER}}" | op inject | kubectl --context "{{CLUSTER}}" apply --server-side --force-conflicts --filename -

	# CRDs from helmfile (render only, extract CRDs, apply)
	helmfile --file "bootstrap/helmfile/crds.yaml" template \
		| yq ea -r -e 'select(.kind == "CustomResourceDefinition")' \
		| kubectl --context "{{CLUSTER}}" apply --server-side --field-manager bootstrap --force-conflicts --filename -

# Sync bootstrap applications via helmfile
[doc('Sync bootstrap applications via helmfile')]
[group('bootstrap')]
apps CLUSTER:
	helmfile --kube-context "{{CLUSTER}}" --file "bootstrap/helmfile/apps.yaml" sync --hide-notes

# Legacy task names (kept for backwards compat)
[doc('Bootstrap Talos & Kubernetes apps [CLUSTER=main]')]
[group('bootstrap')]
talos CLUSTER:
	just bootstrap.bootstrap {{CLUSTER}}

# Run helmfile (crds + apps) manually
[doc('Run helmfile (crds + apps) manually')]
[group('bootstrap')]
helmfile CLUSTER:
	helmfile --file "bootstrap/helmfile/crds.yaml" template \
		| yq ea -r -e 'select(.kind == "CustomResourceDefinition")' \
		| kubectl apply --server-side --field-manager bootstrap --force-conflicts --filename -
	helmfile --kube-context "{{CLUSTER}}" --file "bootstrap/helmfile/apps.yaml" sync --hide-notes
