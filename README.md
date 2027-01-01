# rke2-rancher-ansible

Ansible roles to bring up an HA [RKE2](https://docs.rke2.io/) cluster (3 servers with embedded etcd, plus agents) and install [Rancher](https://ranchermanager.docs.rancher.com/) on top of it with Helm and cert-manager. There's also a rolling upgrade playbook and a reset playbook.

This is a homelab / reference project. I wrote it to have a repeatable way to rebuild an RKE2 + Rancher lab, and it hasn't been validated for production. Try it on disposable VMs first.

[![lint](https://github.com/yateeshhemanth/rke2-rancher-ansible/actions/workflows/ci.yml/badge.svg)](https://github.com/yateeshhemanth/rke2-rancher-ansible/actions/workflows/ci.yml)
[![e2e](https://github.com/yateeshhemanth/rke2-rancher-ansible/actions/workflows/e2e.yml/badge.svg)](https://github.com/yateeshhemanth/rke2-rancher-ansible/actions/workflows/e2e.yml)

## How it fits together

`site.yml` runs in this order:

1. `common` on every node: disables swap, loads `overlay` and `br_netfilter`, sets the forwarding sysctls, and opens the RKE2 ports if firewalld or ufw is already running.
2. `rke2_server` on the first server in `rke2_servers`, which initialises the cluster.
3. `rke2_server` on the other servers, one at a time (`serial: 1`), joining the first.
4. `rke2_agent` on everything in `rke2_agents`.
5. `rancher` on the first server: installs Helm, then cert-manager, then Rancher.

If `kube_vip_enabled` is true, `kube_vip` runs on the servers before RKE2 and puts up a VIP that the other nodes register against. If `rke2_api_vip` is empty, joining nodes register directly with the first server.

## Inventory

`inventories/example/` has 3 servers and 2 agents. The addresses are from the documentation range `192.0.2.0/24`, so copy it and edit:

```bash
cp -r inventories/example inventories/homelab
vim inventories/homelab/hosts.yml
```

Versions and cluster settings live in `inventories/homelab/group_vars/all.yml`. The join token and Rancher bootstrap password come from a vault file:

```bash
cd inventories/homelab/group_vars
cp vault.yml.example vault.yml
vim vault.yml                 # replace CHANGE_ME
ansible-vault encrypt vault.yml
```

The group names matter: `rke2_servers`, `rke2_agents`, and `rke2_cluster` which contains both.

## Deploy

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
make deps                     # ansible collections

ansible -i inventories/homelab/hosts.yml rke2_cluster -m ping
ansible-playbook -i inventories/homelab/hosts.yml site.yml --ask-vault-pass
```

Nodes need SSH with sudo, outbound internet to fetch RKE2 and the Helm charts, and a DNS record for `rancher_hostname` pointing at the cluster.

Get the kubeconfig from the first server (it has admin credentials, keep it private):

```bash
ssh ansible@<first-server> sudo cat /etc/rancher/rke2/rke2.yaml
```

Rancher is then at `https://<rancher_hostname>/` with the bootstrap password from the vault.

## Variables worth knowing

| Variable | Default | |
| --- | --- | --- |
| `rke2_version` | `v1.35.12+rke2r1` | |
| `rancher_version` | `2.15.5` | check the [support matrix](https://www.suse.com/suse-rancher/support-matrix/all-supported-versions/) against the RKE2 version |
| `cert_manager_version` | `v1.22.0` | |
| `rke2_cni` | `canal` | |
| `rke2_cis_profile` | `false` | see below |
| `rke2_api_vip` | `""` | VIP or external LB address for registration |
| `kube_vip_enabled` | `false` | needs `rke2_api_vip` |
| `rancher_hostname` | `rancher.example.com` | |
| `rancher_replicas` | `3` | |

The rest are in `group_vars/all.yml` and the role defaults.

## Upgrade

Take a snapshot first:

```bash
rke2 etcd-snapshot save --name pre-upgrade
```

Bump the versions in `group_vars`, then:

```bash
ansible-playbook -i inventories/homelab/hosts.yml upgrade.yml --ask-vault-pass
```

Servers go one at a time, then agents, then cert-manager and Rancher. `site.yml` won't change an RKE2 version that's already installed, so upgrades go through `upgrade.yml`. One minor version at a time.

## Reset

```bash
ansible-playbook -i inventories/homelab/hosts.yml reset.yml -e rke2_reset_confirm=true
```

Runs the RKE2 uninstall script on every node. This deletes the cluster.

## Notes

- `rke2_cis_profile: true` sets `profile: cis`, creates the `etcd` user and copies RKE2's CIS sysctl file into place. The CIS profile also enables Pod Security Admission restrictions and network policies, which can break workloads that worked before. Some CIS steps are manual, see the [hardening guide](https://docs.rke2.io/security/hardening_guide).
- The upgrade doesn't drain nodes first.
- The firewall tasks only open ports when firewalld or ufw is already active. They don't turn a firewall on.
- RKE2 is installed with the script from `get.rke2.io`. For air-gapped or stricter setups you'd want the tarball method instead.
- `/etc/rancher/rke2/config.yaml` is written with mode `0600`, and tasks that touch the token or bootstrap password use `no_log`.
- `ci.yml` runs `yamllint`, `ansible-lint` and `--syntax-check` on every push; `e2e.yml` installs a real single-node RKE2 cluster on the runner (see below).

## How this is tested

The [`e2e`](https://github.com/yateeshhemanth/rke2-rancher-ansible/actions/workflows/e2e.yml) workflow runs on pushes to `main`, weekly on Mondays, and on manual dispatch. It runs `site.yml` directly against the `ubuntu-latest` runner using the single-server inventory in `ci/hosts.yml`, then:

- waits for the node to report `Ready` and for core `kube-system` workloads (`rke2-coredns`, `rke2-canal`) to be running
- runs `site.yml` a second time and checks that Ansible reports `changed=0` and `failed=0` (idempotence)

Rancher is skipped by default on push runs (`rancher_enabled: false` in `ci/group_vars/all.yml`) to keep CI fast; you can include cert-manager and a single-replica Rancher install by triggering the workflow manually with `install_rancher=true`.

What it does not cover: multi-server HA joins, worker agent joins, `kube-vip`, the CIS hardening profile, `upgrade.yml`, `reset.yml`, or RHEL/Rocky/SUSE hosts.

## TODO

- [ ] Drain and uncordon during upgrades
- [ ] etcd snapshot schedule and a restore playbook
- [ ] Air-gapped install from local artifacts
- [ ] Molecule tests

## License

[MIT](LICENSE)
