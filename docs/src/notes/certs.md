# Certs

## Hardware notes

MS-01, i5-12600H, 96GB DDR5. Dell LSI 9300-e. Lenovo SA120. ZFS Raidz2.

## Caddyfile

```caddyfile
garage-api.davidstewen.com {
reverse_proxy 192.168.10.15:3903
tls /data/certificates/wildcard.crt /data/certificates/wildcard.key
}

garage.davidstewen.com {
reverse_proxy 192.168.10.15:3909
tls /data/certificates/wildcard.crt /data/certificates/wildcard.key
}

nas.davidstewen.com {
reverse_proxy 192.168.10.15:5000
tls /data/certificates/wildcard.crt /data/certificates/wildcard.key
}

portainer.davidstewen.com {
reverse_proxy 192.168.10.15:9090
tls /data/certificates/wildcard.crt /data/certificates/wildcard.key
}

s3.davidstewen.com {
reverse_proxy 192.168.10.15:3900
tls /data/certificates/wildcard.crt /data/certificates/wildcard.key
}
```

## Cert sync

The `caddy-cert-sync` CronJob (`kubernetes/apps/main/network/cert-sync.yaml`)
copies the `davidstewen-com-tls` wildcard cert to the Synology DS918+ daily and restarts CaddyV2.
Trigger it manually:

```sh
kubectl --context main -n network create job --from=cronjob/caddy-cert-sync caddy-cert-sync-manual
```

Fallback from a workstation:

```sh
./hack/cert-extract.sh main caddy && ssh root@192.168.10.15 docker restart CaddyV2
```
