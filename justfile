set quiet
set minimum-version := '1.55.1'
set default-list

# === Bootstrap ===
# Usage:
#   just bootstrap utility     — full bootstrap (all tasks)
#   just nodes utility         — apply Talos config only
#   just k8s utility           — bootstrap k8s only
#   just kubeconfig utility    — fetch kubeconfig only
#   just base utility          — apply base manifests only
#   just apps utility          — sync helmfile only

[doc('Bootstrap a Talos & Kubernetes cluster end-to-end [CLUSTER=main]')]
[group('bootstrap')]
bootstrap CLUSTER:
	#!/usr/bin/env bash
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

	just nodes "${CLUSTER}"
	just k8s "${CLUSTER}"
	just kubeconfig "${CLUSTER}"
	just base "${CLUSTER}"
	just apps "${CLUSTER}"

[doc('Apply Talos configuration to all nodes')]
[group('bootstrap')]
nodes CLUSTER:
	#!/usr/bin/env bash
	set -euo pipefail
	TALOS_DIR="talos/topf/{{CLUSTER}}"
	# Render machine configs from topf patches
	topf --topfconfig "${TALOS_DIR}/topf.yaml" render -o "${TALOS_DIR}/rendered"
	# Apply rendered configs to each node
	for NODE_FILE in "${TALOS_DIR}/rendered"/*.yaml; do
		NODE_HOST=$(basename "${NODE_FILE}" .yaml)
		NODE_IP=$(grep -A1 "${NODE_HOST}" "${TALOS_DIR}/topf.yaml" | grep ip | awk '{print $2}')
		if [ -z "${NODE_IP}" ]; then
			echo "ERROR: could not find IP for node ${NODE_HOST}" >&2
			exit 1
		fi
		echo "Applying ${NODE_HOST} (${NODE_IP})..."
		if ! out=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" --nodes "${NODE_IP}" apply-config --insecure --file "${NODE_FILE}" 2>&1); then
			if echo "${out}" | grep -q "certificate required"; then
				echo "Talos already configured, skipping ${NODE_HOST}"
			else
				echo "${out}" && exit 1
			fi
		fi
	done

[doc('Bootstrap Kubernetes via Talos')]
[group('bootstrap')]
k8s CLUSTER:
	#!/usr/bin/env bash
	set -euo pipefail
	TALOS_DIR="talos/topf/{{CLUSTER}}"
	CONTROLLER=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" config info --output yaml | yq -r '.endpoints[0]')
	until out=$(talosctl --talosconfig "${TALOS_DIR}/talosconfig" --nodes "${CONTROLLER}" bootstrap 2>&1 || true) && echo "${out}" | grep -q "AlreadyExists"; do
		echo "Kubernetes bootstrap in progress, retrying in 5s..."
		sleep 5
	done

[doc('Fetch kubeconfig from the cluster')]
[group('bootstrap')]
kubeconfig CLUSTER:
	#!/usr/bin/env bash
	set -euo pipefail
	CLUSTER="{{CLUSTER}}"
	KUBECONFIG_DIR="kubernetes/clusters/${CLUSTER}"
	mkdir -p "${KUBECONFIG_DIR}"
	CONTROLLER=$(talosctl --talosconfig "talos/topf/${CLUSTER}/talosconfig" config info --output yaml | yq -r '.endpoints[0]')
	talosctl --talosconfig "talos/topf/${CLUSTER}/talosconfig" kubeconfig --nodes "${CONTROLLER}" -f --force-context-name "${CLUSTER}" "${KUBECONFIG_DIR}"

[doc('Apply base manifests (namespaces + secrets + CRDs)')]
[group('bootstrap')]
base CLUSTER:
	#!/usr/bin/env bash
	set -euo pipefail
	export CLUSTER="{{CLUSTER}}"
	KUBECONFIG="talos/topf/${CLUSTER}/kubeconfig"
	CTX="topf@${CLUSTER}"
	# Wait for nodes to register
	until kubectl --kubeconfig "${KUBECONFIG}" --context "${CTX}" get nodes --no-headers 2>/dev/null | grep -q .; do
		echo "Waiting for nodes to register..."
		sleep 5
	done
	# Namespaces + secrets (templated + op inject)
	printf {CLUSTER:''} \
		| minijinja-cli --format json - "bootstrap/kustomize/secrets.yaml.tpl" | op inject | kubectl --kubeconfig "\${KUBECONFIG}" --context "\${CTX}" apply --server-side --force-conflicts --filename -
	# CRDs from helmfile (render only, extract CRDs, apply)
	helmfile --file "bootstrap/helmfile/crds.yaml" template \
		| yq ea -r -e 'select(.kind == "CustomResourceDefinition")' \
		| kubectl --kubeconfig "${KUBECONFIG}" --context "${CTX}" apply --server-side --field-manager bootstrap --force-conflicts --filename -

[doc('Sync bootstrap applications via helmfile')]
[group('bootstrap')]
apps CLUSTER:
	#!/usr/bin/env bash
	set -euo pipefail
	export CLUSTER="{{CLUSTER}}"
	helmfile --kube-context "${CLUSTER}" --file "bootstrap/helmfile/apps.yaml" sync --hide-notes

# Run helmfile (crds + apps) manually
[doc('Run helmfile (crds + apps) manually')]
[group('bootstrap')]
helmfile CLUSTER:
	#!/usr/bin/env bash
	set -euo pipefail
	export CLUSTER="{{CLUSTER}}"
	helmfile --file "bootstrap/helmfile/crds.yaml" template \
		| yq ea -r -e 'select(.kind == "CustomResourceDefinition")' \
		| kubectl apply --server-side --field-manager bootstrap --force-conflicts --filename -
	helmfile --kube-context "${CLUSTER}" --file "bootstrap/helmfile/apps.yaml" sync --hide-notes
