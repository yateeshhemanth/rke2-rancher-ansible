# Longhorn

Longhorn is optional and off by default. Turn it on with:

```yaml
longhorn_enabled: true
```

`site.yml` then does two extra plays after Rancher:

1. On every node, install the iSCSI initiator and NFS client packages, load `iscsi_tcp` and make it load at boot, and enable and start `iscsid`.
2. On the first server, install Helm if it's missing, add the Longhorn chart repo and install or upgrade the `longhorn` chart into `longhorn-system`.

| OS family | Packages |
| --- | --- |
| Debian / Ubuntu | `open-iscsi`, `nfs-common` |
| RHEL / Rocky | `iscsi-initiator-utils`, `nfs-utils` |
| SUSE | `open-iscsi`, `nfs-client` |

| Variable | Default | |
| --- | --- | --- |
| `longhorn_enabled` | `false` | |
| `longhorn_version` | `1.13.1` | chart version |
| `longhorn_default_storage_class` | `false` | make Longhorn the default StorageClass |
| `longhorn_extra_values` | `{}` | extra chart values |
| `longhorn_namespace` | `longhorn-system` | |

`longhorn_default_storage_class` is false because RKE2 already installs `local-path` as the default StorageClass, and I didn't want enabling Longhorn to silently change that. Set it to true, or change the default yourself, if Longhorn should be the default.

On a single node, set the replica count to 1 or volumes stay degraded:

```yaml
longhorn_extra_values:
  defaultSettings:
    defaultReplicaCount: 1
```

Check it:

```bash
kubectl -n longhorn-system get pods
kubectl get storageclass
```

The UI is the `longhorn-frontend` service. It has no authentication of its own, so expose it through an ingress with auth or use `kubectl port-forward`.

Longhorn isn't part of the default e2e run. It can be included by starting the `e2e` workflow manually with `install_longhorn=true`.
