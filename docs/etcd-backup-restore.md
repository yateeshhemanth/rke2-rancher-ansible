# etcd backup and restore

RKE2 with embedded etcd takes snapshots on its own. By default that's every 12 hours, keeping 5 per server under `/var/lib/rancher/rke2/server/db/snapshots`. This repo writes those settings into the server `config.yaml` and adds `backup-restore.yml` for on-demand snapshots and restores.

## Scheduled snapshots

Set these in `group_vars/all.yml`:

| Variable | Default | |
| --- | --- | --- |
| `rke2_etcd_snapshot_schedule_cron` | `"0 */12 * * *"` | cron schedule, server local time |
| `rke2_etcd_snapshot_retention` | `5` | local snapshots kept per server |
| `rke2_etcd_snapshot_compress` | `false` | gzip the snapshot files |
| `rke2_etcd_snapshot_dir` | unset | RKE2 default is `/var/lib/rancher/rke2/server/db/snapshots` |

Scheduled snapshots are named `etcd-snapshot-<node>-<timestamp>`. On-demand ones are named `on-demand-...` unless you give a name, and retention doesn't remove on-demand snapshots. Delete those yourself with `rke2 etcd-snapshot delete <name>` or `prune`.

Changing these values rewrites `config.yaml`, and the role restarts `rke2-server` when that happens. The joining servers restart one at a time (`serial: 1`), and so do the agents if snapshot settings were ever on them (they aren't, snapshots are server-only). Still, I'd do it in a maintenance window on a busy cluster.

## Upload to S3

Snapshots can also go to S3 or an S3-compatible store such as MinIO:

```yaml
rke2_etcd_s3: true
rke2_etcd_s3_bucket: rke2-etcd-snapshots
rke2_etcd_s3_region: ap-south-1
rke2_etcd_s3_folder: homelab
# Only for non-AWS endpoints, host:port without https://
# rke2_etcd_s3_endpoint: minio.example.com:9000
```

The keys come from the vault file:

```yaml
vault_rke2_etcd_s3_access_key: "..."
vault_rke2_etcd_s3_secret_key: "..."
```

Leave both keys empty if the nodes get S3 access from an IAM role or instance credentials. The role stops if `rke2_etcd_s3` is true and the bucket is empty, or if a key still says `CHANGE_ME`.

Other optional settings: `rke2_etcd_s3_retention` (snapshots kept in the bucket, cluster-wide, default 5), `rke2_etcd_s3_insecure` (plain HTTP) and `rke2_etcd_s3_skip_ssl_verify`.

The keys end up in `/etc/rancher/rke2/config.yaml`, which is written with mode `0600`. The bucket needs list, get, put and delete permissions.

Local snapshots on the servers are still useful, but they sit on the same machines as etcd. The S3 copy is the one that helps if all servers are lost.

## On-demand snapshot

```bash
ansible-playbook -i inventories/homelab/hosts.yml backup-restore.yml --ask-vault-pass
# or
make snapshot INVENTORY=inventories/homelab/hosts.yml
```

This runs `rke2 etcd-snapshot save` on every server and then lists the snapshots. Add `-e rke2_snapshot_name=pre-upgrade` to name it. If S3 upload is configured, RKE2 uploads on-demand snapshots too.

To only list:

```bash
ansible-playbook -i inventories/homelab/hosts.yml backup-restore.yml -e rke2_backup_action=list --ask-vault-pass
```

I take one before every upgrade.

## Restore

Restore replaces the current cluster state with the snapshot. Anything created after the snapshot is gone. It follows the RKE2 docs:

1. Stop `rke2-server` on all servers and `rke2-agent` on all agents.
2. On the first server, run `rke2 server --cluster-reset --cluster-reset-restore-path=<snapshot>`. This restores the snapshot and removes the other etcd members.
3. Start `rke2-server` on the first server and wait for `/readyz`.
4. On the other servers, move `/var/lib/rancher/rke2/server/db` aside and start `rke2-server` so they rejoin, one at a time.
5. Start the agents again.

The playbook does this, but only with the confirm flag:

```bash
ansible-playbook -i inventories/homelab/hosts.yml backup-restore.yml \
  -e rke2_backup_action=restore \
  -e rke2_restore_snapshot=on-demand-rke2-server-1-1767225600 \
  -e rke2_restore_confirm=true \
  --ask-vault-pass
```

`rke2_restore_snapshot` can be a file name in the snapshot directory on the first server, or a full path. Without `rke2_restore_confirm=true` the playbook stops before touching anything.

The old data directory on the other servers is moved to `db-before-restore-<timestamp>` instead of deleted, so there's something to go back to if the restore was a mistake. Remove those directories once the cluster looks right.

### Restore from S3

If the snapshot is only in S3, add `-e rke2_restore_from_s3=true` and pass the snapshot file name. RKE2 then downloads it from the bucket configured in `config.yaml`.

If S3 upload is configured but you want to restore a local file, the playbook passes `--etcd-s3=false` so RKE2 doesn't look in the bucket.

### Notes

- The server token is part of the snapshot. Restoring on the same servers works with the existing `config.yaml`. Restoring onto new machines needs the original token.
- Node objects are in the snapshot too. If a node was replaced since the snapshot, delete the old node object afterwards.
- If a restore fails halfway, RKE2 leaves `/var/lib/rancher/rke2/server/db/reset-flag` and refuses another `--cluster-reset`. The playbook removes that file before restoring.
- The restore path hasn't been run in CI. CI only checks that restore stops without the confirm flag, and that taking and listing snapshots works.
