set quiet
set minimum-version := '1.55.1'
set default-list
set default-script
set shell := ['bash', '-euo', 'pipefail', '-c']
set script-interpreter := ['bash', '-euo', 'pipefail']

include "bootstrap/mod.just"

# Run helmfile (crds + apps) manually from root namespace
[doc('Run helmfile (crds + apps) manually')]
[group('bootstrap')]
helmfile CLUSTER:
	helmfile --file "bootstrap/helmfile/crds.yaml" template \
		| yq ea -r -e 'select(.kind == "CustomResourceDefinition")' \
		| kubectl apply --server-side --field-manager bootstrap --force-conflicts --filename -
	helmfile --kube-context "{{CLUSTER}}" --file "bootstrap/helmfile/apps.yaml" sync --hide-notes
