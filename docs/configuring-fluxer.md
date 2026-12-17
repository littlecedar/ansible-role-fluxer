<!--
SPDX-FileCopyrightText: 2026 Joshua Ross

SPDX-License-Identifier: AGPL-3.0-or-later
-->

# Setting up Fluxer

This is an [Ansible](https://www.ansible.com/) role which installs [Fluxer](https://github.com/fluxerapp/fluxer) to run as a [Docker](https://www.docker.com/) container wrapped in a systemd service.

Fluxer is a self-hosted chat and community platform. See the project's [operator documentation](https://docs.fluxer.com/operator/docker/) to learn what Fluxer does and how it is configured.

## Adjusting the playbook configuration

To enable Fluxer with this role, add the following configuration to your `vars.yml` file.

**Note**: the path should be something like `inventory/host_vars/mash.example.com/vars.yml` if you use the [MASH Ansible playbook](https://github.com/mother-of-all-self-hosting/mash-playbook).

```yaml
########################################################################
#                                                                      #
# fluxer                                                               #
#                                                                      #
########################################################################

fluxer_enabled: true

########################################################################
#                                                                      #
# /fluxer                                                              #
#                                                                      #
########################################################################
```

### Set the required settings

Fluxer needs a domain and a user/group to run as. The image runs as UID/GID `65532` by default, so either use that or map the role to the playbook user.

```yaml
fluxer_uid: "{{ mash_playbook_uid }}"
fluxer_gid: "{{ mash_playbook_gid }}"
```

If you are not using the MASH playbook, set `fluxer_uid` and `fluxer_gid` to numeric IDs such as `65532`.

Set the hostname at which Fluxer is served:

```yaml
fluxer_hostname: "example.com"
```

`fluxer_domain` (rendered as `FLUXER_DOMAIN`) defaults to `fluxer_hostname`. Override `fluxer_domain` only when Fluxer should use a different address, such as a public IP on a home network. Do not include a scheme such as `https://`.

After adjusting the hostname, make sure your DNS records point the domain to your server.

### Proxy mode (default)

By default the role runs Fluxer in proxy mode (`fluxer_edge_mode: proxy`), so Fluxer serves plain HTTP on port 8080 and Traefik terminates HTTPS. The role attaches Traefik labels and connects the container to `fluxer_container_network`; wire the Traefik network with `fluxer_container_additional_networks_auto` or `fluxer_container_additional_networks_custom` as your playbook does for other services.

Voice and video ports `7881/tcp` and `7882/udp` are published automatically when `fluxer_livekit_enabled` is true. Open both in any firewall in front of the machine.

To publish the HTTP port on the host instead of, or in addition to, Traefik, set `fluxer_container_http_host_bind_port`, for example `127.0.0.1:8080`.

### Direct (bundled) mode

To let Fluxer serve HTTPS itself on ports 80 and 443 without a reverse proxy, set:

```yaml
fluxer_edge_mode: bundled
```

In this mode the role publishes `80/tcp`, `443/tcp`, and `443/udp`, plus the voice ports when voice is enabled. Traefik labels are disabled by default in this mode. Fluxer obtains its own certificate, so ports 80 and 443 must be reachable from the internet and DNS must point at the machine before the first start.

### Tunnel mode

To run Fluxer behind a tunnel such as Cloudflare Tunnel, set:

```yaml
fluxer_edge_mode: tunnel
```

Fluxer serves plain HTTP on port 8080, which the role publishes on `127.0.0.1:8080` by default. Point the tunnel at `http://127.0.0.1:8080`. Override `fluxer_container_http_host_bind_port` if the tunnel reaches the container another way.

### Voice and video

Voice and video are enabled by default (`fluxer_livekit_enabled: true`). On a home network, or when STUN discovers the wrong address, set the public IPv4 address explicitly:

```yaml
fluxer_livekit_node_ip: "203.0.113.10"
```

Setting `fluxer_livekit_node_ip` automatically disables STUN external-IP discovery: Fluxer sets `FLUXER_LIVEKIT_USE_EXTERNAL_IP=false` when the node IP is set and leaves it at its default when it is unset.

To run without voice and video, set `fluxer_livekit_enabled: false`. The role then sets `FLUXER_LIVEKIT_ENABLED=false` and does not publish the voice ports.

### Secrets

Fluxer supports reading any setting from a file by adding the `_FILE` suffix to its name and pointing it at a path inside the container. The role can mount a host directory read-only at `/run/secrets`:

```yaml
fluxer_container_secrets_path_host: "/path/to/fluxer-secrets"

fluxer_environment_variables_additional_variables: |
  FLUXER_EMAIL_SMTP_PASSWORD_FILE=/run/secrets/smtp-password
```

The secret files must be readable by `fluxer_uid`:`fluxer_gid`. Because `fluxer.env` is processed by Docker's env-file parser, passwords containing `$` must be supplied through a `_FILE` setting rather than written inline.

### Other environment variables

Use `fluxer_environment_variables_additional_variables` for any other Fluxer setting, such as email, S3 storage, backups, or update checks. `fluxer_environment_variables_tz` controls the `TZ` variable and defaults to `UTC`.

`fluxer_install_method` defaults to `docker` and is rendered as `FLUXER_INSTALL_METHOD`, which controls the upgrade command shown in the admin panel. Set it to an empty string to omit it.

### Data and backups

Fluxer keeps its database, uploads, search index, certificates, and keys in `/var/lib/fluxer`. The role bind-mounts `fluxer_data_path` (default `/fluxer/data`) there. Keep this path on a local Linux file system; PostgreSQL can lose data on network shares.

Take a backup with:

```sh
docker exec <fluxer_identifier> fluxerd backup --out - > fluxer-backup.tar.zst
```

Replace `<fluxer_identifier>` with the container name, which is `fluxer` by default or `mash-fluxer` under the MASH playbook.

## Installing

After configuring the playbook, run the installation command of your playbook as below:

```sh
ansible-playbook -i inventory/hosts setup.yml --tags=setup-all,start
```

If you use the MASH playbook, the shortcut commands with the [`just` program](https://github.com/mother-of-all-self-hosting/mash-playbook/blob/main/docs/just.md) are also available: `just install-all` or `just setup-all`.

The first start takes a minute or two while Fluxer creates its database, passwords, and keys. Once the container is healthy, print the setup token and open the site to create the first admin account:

```sh
docker exec <fluxer_identifier> fluxerd setup-token
```

## Upgrades

The image version is pinned in `fluxer_version` and kept current by Renovate. To upgrade, update `fluxer_version` and run the installation command again. Data in `fluxer_data_path` is kept across upgrades.

The role waits 130 seconds for the container to stop before killing it, so Fluxer's bundled PostgreSQL can shut down cleanly. Do not shorten `fluxer_container_stop_grace_time_seconds`.

## Uninstalling

To uninstall Fluxer, set `fluxer_enabled: false` and run the setup tags:

```sh
ansible-playbook -i inventory/hosts setup.yml --tags=setup-all
```

The role stops and disables the systemd unit, removes it, and deletes the container network when `fluxer_container_network_deletion_enabled` is true. It also removes `fluxer_base_path` (including the default data path) unless `fluxer_base_path_deletion_enabled` is false. Set `fluxer_base_path_deletion_enabled: false` to keep the data for a later reinstall, and back up first if the data matters.

## Troubleshooting

### Check the service's logs

You can find the logs in [systemd-journald](https://www.freedesktop.org/software/systemd/man/systemd-journald.service.html) by logging in to the server with SSH and running `journalctl -fu fluxer` (or how you/your playbook named the service, e.g. `mash-fluxer`).

### Check container health and configuration

Run `docker ps` to see whether the container reports `healthy`. To validate the rendered settings without starting anything, run:

```sh
docker exec <fluxer_identifier> fluxerd check-config
```

### Traefik returns 502

Make sure Traefik and Fluxer share a Docker network. In proxy mode, `fluxer_container_labels_traefik_docker_network` must name a network the container is attached to, and `fluxer_container_http_port` must be `8080`.

### Voice calls fail

Open `7881/tcp` and `7882/udp` in every firewall in front of the machine. On a home network, set `fluxer_livekit_node_ip` to the public IPv4 address, not the machine's private address.

### Fluxer refuses to start after changing the user

Data created by an earlier start belongs to the user that started it. Fluxer exits with a message naming both user IDs when another user starts it. Either start Fluxer as the old user again or stop it and change ownership of `fluxer_data_path` to the new `fluxer_uid`:`fluxer_gid`.

### Secrets are not readable

Files under `fluxer_container_secrets_path_host` keep their host ownership and mode. Make sure each file is readable by `fluxer_uid`:`fluxer_gid`, and that the `_FILE` setting points at the path inside the container (for example `/run/secrets/smtp-password`).
