---
description: Authentication and authorization patterns — Authentik OIDC, Envoy Gateway SecurityPolicies, API key auth, and service accounts
---

# Access & Authentication

How services are exposed and who can reach them. Three layers:

1. **Identity** — Authentik (OIDC) for human users
2. **Gateway** — Envoy Gateway `SecurityPolicy` for request-level auth
3. **Cluster** — Kubernetes ServiceAccounts for agents

## Identity Provider

[Authentik](https://goauthentik.io/) runs in the `security` namespace as the
central identity provider for all human-facing apps. It is deployed via Helm
from the `authentik` OCI chart with a CloudNativePG database (`authentik-rw.security.svc`).

### Domain

The OIDC issuer is `https://id.davidstewen.com/application/o/<client>/`.

Applications are registered as OIDC clients in Authentik, and their credentials
are stored in 1Password as `ExternalSecret` items (e.g., `headlamp`, `opencode`,
`litellm`, `grafana`, `paperless`).

### Apps with OIDC

These apps use Authentik OIDC for user login:

| App | Namespace | Auth method |
|-----|-----------|-------------|
| Grafana | `observability` | `auth.generic_oauth` in Grafana config |
| Headlamp | `flux-system` | OIDC via Envoy `SecurityPolicy` |
| OpenClaw (Image UI) | `llm` | OIDC via Envoy `SecurityPolicy` |
| OpenClaw (Code Server) | `llm` | OIDC via Envoy `SecurityPolicy` |
| OpenCode | `llm` | OIDC via Envoy `SecurityPolicy` |
| Paperless | `self-hosted` | `auth.generic_oauth` in Paperless config |
| LiteLLM | `llm` | GENERIC OAuth in proxy config |
| Miso Gallery | `llm` | OIDC via `ExternalSecret` |
| Open WebUI | `llm` | OIDC via `ExternalSecret` |
| Dispatch | `llm` | OIDC via `ExternalSecret` |
| Hermes | `llm` | OIDC via `ExternalSecret` |
| Waypoint | `self-hosted` | OIDC via `ExternalSecret` |
| ROMM | `games` | OIDC via `ExternalSecret` |
| Autobrr | `downloads` | OIDC via `ExternalSecret` |
| Radarr | `downloads` | OIDC via `ExternalSecret` |
| Sonarr | `downloads` | OIDC via `ExternalSecret` |

### Adding an app to Authentik

1. Register a new OIDC application in Authentik (client type: confidential)
2. Configure callback URL: `https://<hostname>/oauth2/callback`
3. Create a 1Password item for the client credentials
4. Add an `ExternalSecret` in the app's manifest to pull credentials from 1Password
5. Add a `SecurityPolicy` targeting the app's HTTPRoute with OIDC config

## Envoy Gateway Security Policies

[Envoy Gateway](https://www.envoyproxy.io/docs/envoy/latest/start/virtual-services/) provides
request-level authentication via `SecurityPolicy` CRDs. Two auth methods are used:

### OIDC (human users)

```yaml
# Example: kubernetes/apps/base/llm/opencode/securitypolicy.yaml
apiVersion: gateway.envoyproxy.io/v1alpha1
kind: SecurityPolicy
metadata:
  name: opencode-oidc
spec:
  targetRefs:
    - group: gateway.networking.k8s.io
      kind: HTTPRoute
      name: opencode
  oidc:
    provider:
      issuer: https://id.davidstewen.com/application/o/opencode/
    clientIDRef:
      group: ""
      kind: Secret
      name: opencode-oidc
    clientSecret:
      group: ""
      kind: Secret
      name: opencode-oidc
    redirectURL: https://opencode.davidstewen.com/oauth2/callback
    scopes: ["openid", "email", "profile", "offline_access"]
```

The `redirectURL` must be a path under the app's hostname. The `logoutPath`
triggers the logout flow.

### API Key (machine users)

The MCP gateway uses API key authentication instead of OIDC:

```yaml
# kubernetes/apps/base/llm/toolhive/config/securitypolicy.yaml
apiVersion: gateway.envoyproxy.io/v1alpha1
kind: SecurityPolicy
metadata:
  name: mcp-gateway-api-key
spec:
  targetRefs:
    - group: gateway.networking.k8s.io
      kind: HTTPRoute
      name: mcp-gateway
  apiKeyAuth:
    credentialRefs:
      - group: ""
      kind: Secret
      name: mcp-gateway-api-keys
    extractFrom:
      - headers:
          - x-api-key
    sanitize: true
```

API keys are stored in the `mcp-gateway-api-keys` Secret (1Password item `toolhive`)
and rotated periodically. The Gatus health check expects HTTP 401 without a valid key.

## HTTPRoute exposure

Services are exposed through two Envoy Gateways:

| Gateway | Exposure | DNS target | Use case |
|---------|----------|------------|----------|
| `envoy-internal` | LAN only (via Router/Gateway) | `internal.davidstewen.com` | Admin tools, LAN services |
| `envoy-external` | Directly exposed (router port forwarding to LB IP) | `external.davidstewen.com` | Public services |

HTTPRoutes are defined in `kubernetes/apps/base/` and shared across clusters.
Cluster-specific configuration (subdomain, replicas) is done via Flux `postBuild.substitute`.

### Internal-only apps

These are accessible from LAN only (no external exposure):

- **Forgejo** (`forgejo.davidstewen.com`) — Git server, no auth on gateway (uses Forgejo's own auth)
- **Headlamp** (Headlamp dashboard) — OIDC protected
- **Home Assistant** (`hass.davidstewen.com`) — Home automation dashboard

### External apps with OIDC

- **OpenClaw** (Image UI, Code Server) — OIDC via Authentik
- **OpenCode** (Web UI, API) — Web UI: OIDC; API: basic auth
- **LiteLLM** — GENERIC OAuth via Authentik
- **MCP Gateway** (`mcp.davidstewen.com`) — API key auth

### External without gateway auth

Some services rely on application-level auth only:

- **Forgejo** — authenticates via Forgejo's own session management
- **GitHub Webhook** — verifies webhook signatures from GitHub

## Kubernetes Service Accounts

Agents and automated tools use ServiceAccounts, not human credentials:

| ServiceAccount | Access | Auth method |
|----------------|--------|-------------|
| `kubectl-mcp-readonly` | Cluster read-only (all namespaces) | ClusterRole + ClusterRoleBinding |
| MCP tools (ToolHive) | In-cluster MCP gateway | Internal network, no auth |

The `kubectl-mcp-readonly` ServiceAccount has a split ClusterRole setup:
- `kubectl-mcp-readonly` — aggregation-based, mirrors Kubernetes `view` ClusterRole
- `kubectl-mcp-readonly-explicit` — rules not covered by aggregation

This split is mandatory: a ClusterRole with `aggregationRule` has its `rules`
field owned by the aggregation controller, so explicit rules must go in a
separate ClusterRole.

## Talos API Authentication

The Kubernetes API server is configured with `KubeAuthenticationConfig`
(Talos v1.14) in `talos/topf/<cluster>/control-plane/00-cluster.yaml`.

Currently, anonymous access is allowed only for health check paths
(`/livez`, `/readyz`, `/healthz`). JWT authentication is configured but empty
(`jwt: []`) — no OIDC provider is set up for the API server yet.

This means cluster access is via Talos admin kubeconfigs (generated with
`talosctl kubeconfig`), not through an identity provider.

## Adding a New Authenticated Service

To add a new app with Authentik OIDC:

1. **Register client in Authentik** — create OIDC application with callback URL
2. **Store credentials in 1Password** — client ID and secret
3. **Create ExternalSecret** — pull credentials into Kubernetes
4. **Define HTTPRoute** — in `kubernetes/apps/base/<app>/httproute.yaml`
5. **Add SecurityPolicy** — target the HTTPRoute with OIDC configuration
6. **Update gateway config** — if needed, adjust `ClientTrafficPolicy` or `BackendTrafficPolicy`

For apps that use application-level auth (like Grafana, Paperless), configure
the OAuth settings in the application's configmap instead of using
`SecurityPolicy`.
