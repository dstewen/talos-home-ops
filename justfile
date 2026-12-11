set quiet
set minimum-version := '1.55.1'
set default-list
set default-script
set shell := ['bash', '-euo', 'pipefail', '-c']
set script-interpreter := ['bash', '-euo', 'pipefail']

# Bootstrap (ported from joryirving/home-ops .taskfiles/bootstrap/Taskfile.yaml)
mod? boot '.justfiles/bootstrap.just'

[doc('Bootstrap Talos & Kubernetes cluster end-to-end [CLUSTER=utility]')]
bootstrap CLUSTER:
	just boot.bootstrap {{CLUSTER}}

[group('talos')]
mod? talos 'talos'

# Secret management (per-cluster, 1Password)
[group('talos-secrets')]
mod? talos-secrets 'talos-secrets'

# VolSync Recipes
[group('volSync')]
mod? volsync '.justfiles/volsync'

[private]
log lvl msg *args:
    gum log -t rfc3339 -s -l "{{ lvl }}" "{{ msg }}" {{ args }}

# === template ===

[group('template')]
mod? template 'template'

[doc('Render and validate configuration files')]
[group('template')]
configure:
    just template configure

[doc('Initialize configuration files (cluster.toml, age key, deploy key, webhook token)')]
[group('template')]
init:
    just template init
