# rke2-rancher-ansible

Ansible project that deploys a highly available [RKE2](https://docs.rke2.io/) cluster (3 server nodes and any number of agents) and installs [Rancher](https://ranchermanager.docs.rancher.com/) on it with Helm and cert-manager.

> **Reference / homelab project.** This is a personal lab project for learning and demonstrating RKE2, Rancher and Ansible automation. It has not been validated for production use. Review every variable, test it on disposable machines, and adapt it before using it anywhere important.

[![lint](https://github.com/yateeshhemanth/rke2-rancher-ansible/actions/workflows/ci.yml/badge.svg)](https://github.com/yateeshhemanth/rke2-rancher-ansible/actions/workflows/ci.yml)

## Architecture

```mermaid
flowchart TB
    admin["Admin workstation<br/>ansible-playbook site.yml"]

    subgraph lb["Registration endpoint"]
        vip["kube-vip VIP (optional)<br/>or external load balancer<br/>rke2_api_vip"]
    end

    subgraph servers["rke2_servers (embedded etcd, HA)"]
        s1["rke2-server-1<br/>initial server"]
        s2["rke2-server-2"]
        s3["rke2-server-3"]
    end

    subgraph agents["rke2_agents"]
        a1["rke2-agent-1"]
        a2["rke2-agent-N"]
    end

    subgraph platform["Platform components (Helm)"]
        cm["cert-manager"]
        rancher["Rancher<br/>rancher.example.com"]
    end

    admin -- SSH --> servers
    admin -- SSH --> agents
    s2 -- "joins on :9345" --> vip
    s3 -- "joins on :9345" --> vip
    a1 -- "joins on :9345" --> vip
    a2 -- "joins on :9345" --> vip
    vip --> servers
    s1 --- cm
    cm --- rancher
```

If `rke2_api_vip` is empty, joining servers and agents register directly against the first server instead of a VIP.

## Features

- **Role-based and idempotent.** Re-running `site.yml` converges to the declared state and reports no changes when nothing changed.
- **HA control plane.** The first server initialises the embedded etcd cluster; the other servers join one at a time (`serial: 1`).
- **Host preparation.** Disables swap, loads `overlay` and `br_netfilter`, sets forwarding sysctls, and opens the RKE2 ports if firewalld or ufw is active.
- **Pinned versions.** RKE2, Rancher, cert-manager, Helm and kube-vip versions are pinned in `group_vars`.
- **CIS profile toggle.** `rke2_cis_profile: true` starts RKE2 with `profile: cis`, creates the `etcd` user and applies the CIS sysctl file shipped by RKE2.
- **Optional VIP.** Use kube-vip (ARP mode, static pod) or point `rke2_api_vip` at an external load balancer.
- **Rancher via Helm.** Installs cert-manager, then Rancher with a configurable hostname and replica count.
- **Secrets in ansible-vault.** The cluster join token and the Rancher bootstrap password come from an encrypted vault file.
- **Upgrade and reset playbooks.** `upgrade.yml` does a rolling upgrade; `reset.yml` uninstalls RKE2 and refuses to run without explicit confirmation.
- **CI.** GitHub Actions runs yamllint, ansible-lint and `--syntax-check` on all playbooks.

## Repository layout

```
.
├── ansible.cfg
├── site.yml                  # prepare nodes, build cluster, install Rancher
├── upgrade.yml               # rolling upgrade of servers, agents, then Rancher
├── reset.yml                 # uninstall RKE2 (requires rke2_reset_confirm=true)
├── inventories/
│   └── example/
│       ├── hosts.yml         # 3 servers + 2 agents, documentation addresses only
│       └── group_vars/
│           ├── all.yml       # pinned versions and cluster settings
│           └── vault.yml.example
├── roles/
│   ├── common/               # OS prep: swap, modules, sysctl, firewalld/ufw
│   ├── rke2_server/          # first server init and joining servers
│   ├── rke2_agent/           # worker nodes
│   ├── kube_vip/             # optional API VIP static pod
│   └── rancher/              # Helm, cert-manager, Rancher
├── requirements.yml          # Ansible collections
├── requirements.txt          # Python tooling
├── Makefile
├── .ansible-lint
├── .yamllint
└── .github/workflows/ci.yml
```

## Prerequisites

- A control machine with Python 3.11+ and the tools in `requirements.txt`.
- Three server nodes and zero or more agent nodes running a supported Linux (RHEL-family, Debian/Ubuntu or SUSE), reachable over SSH with sudo.
- Nodes that meet the [RKE2 requirements](https://docs.rke2.io/install/requirements) (CPU, memory, unique hostnames, ports open between nodes).
- Outbound internet access from the nodes to download RKE2, Helm and the Helm charts, or a mirror configured separately.
- A DNS record for `rancher_hostname` pointing at the cluster (any server or agent node, the VIP, or a load balancer).

## Quickstart

```bash
git clone https://github.com/yateeshhemanth/rke2-rancher-ansible.git
cd rke2-rancher-ansible

python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
make deps

# 1. Copy the example inventory and put in your own hosts
cp -r inventories/example inventories/homelab
vim inventories/homelab/hosts.yml
vim inventories/homelab/group_vars/all.yml

# 2. Create and encrypt the vault file
cd inventories/homelab/group_vars
cp vault.yml.example vault.yml
vim vault.yml            # replace the CHANGE_ME placeholders
ansible-vault encrypt vault.yml
cd ../../..

# 3. Check connectivity, then deploy
ansible -i inventories/homelab/hosts.yml rke2_cluster -m ping
ansible-playbook -i inventories/homelab/hosts.yml site.yml --ask-vault-pass
```

With the default inventory path, `make site` runs the same deployment.

Fetch the kubeconfig from the first server (it contains admin credentials, so keep it private):

```bash
ssh ansible@<first-server> sudo cat /etc/rancher/rke2/rke2.yaml
```

Then open `https://<rancher_hostname>/` and log in with the bootstrap password.

## Variables

Defined in `inventories/example/group_vars/all.yml` unless noted.

| Variable | Default | Description |
| --- | --- | --- |
| `rke2_version` | `v1.35.12+rke2r1` | RKE2 version to install. |
| `rancher_version` | `2.15.5` | Rancher Helm chart version. |
| `cert_manager_version` | `v1.22.0` | cert-manager Helm chart version. |
| `helm_version` | `v3.19.4` | Helm version installed on the first server. |
| `kube_vip_version` | `v1.3.3` | kube-vip image tag. |
| `rke2_channel` | `stable` | Release channel used by the RKE2 install script. |
| `rke2_cni` | `canal` | CNI plugin for RKE2. |
| `rke2_cis_profile` | `false` | Start RKE2 with `profile: cis` and apply CIS host prerequisites. |
| `rke2_tls_san` | `[]` | Extra names or addresses added to the API server certificate. |
| `rke2_api_vip` | `""` | VIP or load balancer address used for registration. Empty means the first server. |
| `kube_vip_enabled` | `false` | Deploy kube-vip as a static pod on the servers. Requires `rke2_api_vip`. |
| `kube_vip_interface` | `""` | Interface for kube-vip. Empty lets kube-vip pick the default. |
| `common_disable_swap` | `true` | Disable swap now and in `/etc/fstab`. |
| `common_manage_firewall` | `true` | Open RKE2 ports when firewalld or ufw is active. |
| `rancher_hostname` | `rancher.example.com` | Hostname for the Rancher UI and API. |
| `rancher_replicas` | `3` | Number of Rancher replicas. |
| `rancher_chart_repo` | `https://releases.rancher.com/server-charts/stable` | Rancher Helm repository. |
| `rancher_extra_values` | `{}` | Extra values passed to the Rancher chart. |
| `rke2_token` | from vault | Cluster join token, read from `vault_rke2_token`. |
| `rancher_bootstrap_password` | from vault | Initial Rancher password, read from `vault_rancher_bootstrap_password`. |
| `rke2_reset_confirm` | `false` | Must be `true` for `reset.yml` to do anything. |

Check the [Rancher support matrix](https://www.suse.com/suse-rancher/support-matrix/all-supported-versions/) before changing the pinned RKE2 and Rancher versions, so the two stay compatible.

## Upgrade

1. Take an etcd snapshot on a server node:
   ```bash
   rke2 etcd-snapshot save --name pre-upgrade
   ```
2. Update `rke2_version`, `rancher_version` or `cert_manager_version` in `group_vars`.
3. Run the rolling upgrade:
   ```bash
   ansible-playbook -i inventories/homelab/hosts.yml upgrade.yml --ask-vault-pass
   ```

`upgrade.yml` upgrades servers one at a time, then agents one at a time, then cert-manager and Rancher. `site.yml` refuses to change an installed RKE2 version, so version changes always go through `upgrade.yml`. Upgrade one minor Kubernetes version at a time.

## Reset

`reset.yml` runs the RKE2 uninstall script on every node and removes leftover configuration. It deletes the cluster and its data.

```bash
ansible-playbook -i inventories/homelab/hosts.yml reset.yml -e rke2_reset_confirm=true
```

## Security notes

- **CIS hardening.** With `rke2_cis_profile: true`, the role creates the `etcd` user, sets `profile: cis` in the server config and copies RKE2's `rke2-cis-sysctl.conf` into `/etc/sysctl.d/` before the service starts. RKE2's CIS profile also turns on Pod Security Admission restrictions and network policies, which can affect workloads. See the [RKE2 CIS hardening guide](https://docs.rke2.io/security/hardening_guide) for the full list and any manual steps, and run a CIS scan to verify.
- **Vault.** Keep `vault.yml` encrypted and never commit it or the vault password. Both are listed in `.gitignore`. Tasks that write the token or the bootstrap password use `no_log`.
- **Config permissions.** `/etc/rancher/rke2/config.yaml` is written with mode `0600`.
- **Placeholders only.** The example inventory uses RFC 5737 documentation addresses (`192.0.2.0/24`) and `example.com` names.
- **Firewall.** The `common` role opens ports only if firewalld or ufw is already active; it does not enable a firewall. Restrict node-to-node traffic to trusted networks.
- **Supply chain.** The RKE2 install script is downloaded from `https://get.rke2.io`. In stricter environments, download and verify it out of band, or use the air-gap install method.

## Roadmap

- [ ] Optional air-gapped installation from local artifacts
- [ ] etcd snapshot schedule and restore playbook
- [ ] Drain and uncordon nodes during rolling upgrades
- [ ] Molecule tests with disposable VMs or containers
- [ ] Optional private registry mirror configuration

## License

[MIT](LICENSE) © 2027 Yateesh Hemanth
