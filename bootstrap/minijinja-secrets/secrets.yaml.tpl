---
apiVersion: v1
kind: Namespace
metadata:
  name: actions-runner-system
---
apiVersion: v1
kind: Namespace
metadata:
  name: cert-manager
---
apiVersion: v1
kind: Namespace
metadata:
  name: external-secrets
---
apiVersion: v1
kind: Namespace
metadata:
  name: flux-system
---
apiVersion: v1
kind: Namespace
metadata:
  name: kube-system
---
apiVersion: v1
kind: Namespace
metadata:
  name: kube-tools
---
apiVersion: v1
kind: Namespace
metadata:
  name: network
---
apiVersion: v1
kind: Namespace
metadata:
  name: observability
---
apiVersion: v1
kind: Namespace
metadata:
  name: self-hosted
---
apiVersion: v1
kind: Namespace
metadata:
  name: storage
---
apiVersion: v1
kind: Secret
metadata:
  name: onepassword-connect-credentials-secret
  namespace: external-secrets
data:
  1password-credentials.json: op://Kubernetes/1password-{{ CLUSTER }}/OP_SESSION_JSON
---
apiVersion: v1
kind: Secret
metadata:
  name: onepassword-connect-vault-secret
  namespace: external-secrets
stringData:
  OP_CONNECT_TOKEN: op://Kubernetes/1password-{{ CLUSTER }}/OP_CONNECT_TOKEN
---
apiVersion: v1
kind: Secret
metadata:
  name: davidstewen-com-tls
  namespace: network
data:
  tls.crt: {{ op_secret("Kubernetes", "davidstewen-com-tls", "tls.crt") }}
  tls.key: {{ op_secret("Kubernetes", "davidstewen-com-tls", "tls.key") }}
