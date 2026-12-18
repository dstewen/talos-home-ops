# Cilium

## Opnsense BGP

main (ASN 65001) and utility (ASN 65002) peer with the Opnsense (ASN 65000) via `CiliumBGPClusterConfig` in `kubernetes/apps/<cluster>/kube-system/cilium/networking.yaml`. The test cluster doesn't use BGP; it announces LoadBalancer IPs with a `CiliumL2AnnouncementPolicy`.

Opnsense BGP config (the same snippet is kept in `docs/src/assets/bgp.conf`):

```sh
router bgp 65000
  bgp router-id 192.168.10.1
  no bgp ebgp-requires-policy

  neighbor k8s.main peer-group
  neighbor k8s.main remote-as 65001

  neighbor k8s.utility peer-group
  neighbor k8s.utility remote-as 65002

  neighbor 10.200.15.51 peer-group k8s.main
  neighbor 10.200.15.52 peer-group k8s.main
  neighbor 10.200.15.53 peer-group k8s.main
  neighbor 10.200.15.31 peer-group k8s.utility
  neighbor 10.200.15.32 peer-group k8s.utility
  neighbor 10.200.15.33 peer-group k8s.utility

  address-family ipv4 unicast
    neighbor k8s.main next-hop-self
    neighbor k8s.main soft-reconfiguration inbound
    neighbor k8s.utility next-hop-self
    neighbor k8s.utility soft-reconfiguration inbound
  exit-address-family
exit
```
