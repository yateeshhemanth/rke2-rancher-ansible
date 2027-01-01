# Private registries and air-gapped installs

Two separate things are covered here:

- `registries.yaml`, so nodes pull images through a private registry or mirror.
- `rke2_airgap_enabled`, so RKE2 itself is installed from local files instead of downloading.

## registries.yaml

If `rke2_registry_mirrors` or `rke2_registry_configs` is not empty, the `common` role writes `/etc/rancher/rke2/registries.yaml` on every node with mode `0600`. If both are empty, the role removes the file if it wrote one earlier. A change to this file restarts RKE2 if it's already running. On a first install the file is written before RKE2 starts.

```yaml
rke2_registry_mirrors:
  docker.io:
    endpoint:
      - "https://registry.example.com"
  registry.k8s.io:
    endpoint:
      - "https://registry.example.com"
    rewrite:
      "^(.*)": "k8s/$1"

rke2_registry_configs:
  registry.example.com:
    auth:
      username: "{{ vault_registry_username }}"
      password: "{{ vault_registry_password }}"
    tls:
      ca_file: /etc/rancher/rke2/registry-ca.crt
```

The mirror keys are the upstream registries. `docker.io` covers images without a registry in their name. `rewrite` is optional and maps image paths when the mirror stores them under a different project.

`configs` is keyed by the registry host (with port if it isn't 443). It can hold `auth` (`username`/`password`, `auth`, or `identitytoken`) and `tls` (`ca_file`, `cert_file`, `key_file`, `insecure_skip_verify`). Put credentials in the vault file and add the matching `vault_` entries there. If the registry CA isn't trusted by the OS, copy the CA file to the nodes yourself and point `ca_file` at it.

The task uses `no_log`, so credentials don't show up in the Ansible output.

To check what a node uses:

```bash
sudo cat /etc/rancher/rke2/registries.yaml
sudo /var/lib/rancher/rke2/bin/crictl pull docker.io/library/busybox:latest
```

## Air-gapped install

With `rke2_airgap_enabled: true` the roles don't download `install.sh`. They run the copy in the artifact directory with `INSTALL_RKE2_ARTIFACT_PATH`, which makes the install script use the local tarball and checksums.

On a machine with internet access, download the files for the pinned version and architecture (amd64 shown):

```bash
mkdir rke2-artifacts && cd rke2-artifacts
V=v1.35.12+rke2r1
curl -sfL https://get.rke2.io -o install.sh
curl -LO "https://github.com/rancher/rke2/releases/download/${V/+/%2B}/rke2.linux-amd64.tar.gz"
curl -LO "https://github.com/rancher/rke2/releases/download/${V/+/%2B}/sha256sum-amd64.txt"
curl -LO "https://github.com/rancher/rke2/releases/download/${V/+/%2B}/rke2-images.linux-amd64.tar.zst"
```

Then either copy that directory to `/opt/rke2-artifacts` on every node yourself, or keep it on the Ansible controller and let the role copy it:

```yaml
rke2_airgap_enabled: true
rke2_airgap_artifact_path: /opt/rke2-artifacts
rke2_airgap_artifacts_src: /srv/rke2-artifacts   # on the controller, optional
```

The role checks that `install.sh`, `rke2.linux-<arch>.tar.gz` and `sha256sum-<arch>.txt` are there and stops with a clear message if not. It copies any `rke2-images*.tar*` files into `/var/lib/rancher/rke2/agent/images/`, where RKE2 imports them at startup. If there's no image archive and no `rke2_registry_mirrors`, it stops, because the node would have no way to get the images.

Two ways to get images to the nodes:

- Image tarballs on each node, as above. Simple for a small lab.
- A private registry that already has the RKE2 images, plus `rke2_registry_mirrors` pointing at it. Then the image archive isn't needed.

### What air-gap doesn't cover yet

- Helm is still downloaded from `get.helm.sh`, and cert-manager, Rancher and Longhorn are pulled from their chart repositories and image registries. In a real air-gapped setup those charts and images have to be mirrored too, or installed from local chart files. I haven't automated that.
- OS packages (for example the Longhorn prerequisites) need a local package mirror.
- On SELinux systems the `rke2-selinux` RPM has to be installed from local packages.
- Upgrades use the same install tasks, so `upgrade.yml` works air-gapped as long as the new version's artifacts are in the artifact directory. With image tarballs, put the new image archive there too.

The air-gap path isn't exercised in CI, since the runner has internet access and the test checks the normal install.
