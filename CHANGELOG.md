# Changelog

## [0.2.0] - 2026-12-11

Security and correctness hardening after reviewing the container JSON, the `security` CLI
and the 0.1.0 script.

### Security

- Keychain writes no longer put the secret on the host's `security` argv. `kc_store` drives
  `security`'s own hidden `-w` prompt over a pty (`expect`), so values are invisible to
  `ps`. `security`'s prompt buffer is 128 bytes, so longer values are split into
  `<account>.1`…`<account>.N` rows with the count in `<account>.0`; reads, `secrets rm` and
  `--copy-secrets` reassemble or delete them as one value.
- `llmenv rm` refuses to delete anything when stdin is not a TTY unless `-f` is passed, and
  probes the container service first. Previously a dead service made `container_exists`
  false and wiped home and keychain while leaving the container alive.
- A failed `container rm` is now fatal instead of ignored.
- `down` checks the env's recorded owner before reporting `does not exist`, and never
  reports a dead service as a missing env.
- `up` validates the decoded SSH key (`base64 -d` status plus a `PRIVATE KEY` check) and
  aborts instead of writing an empty/garbage key.
- `/run/secrets/env` and the SSH key are staged in a per-PID temp file and `mv`-ed into
  place, so concurrent `up`s never source a half-written file.
- `secrets`, `secrets set` and `secrets rm` now claim the env name (writing `meta.json` on
  first use), so a second project with the same basename can no longer read or plant rows
  for the first. `--copy-secrets` fails loudly on an unreadable source row instead of
  skipping it.

### Fixed

- `meta.json` is read and written with `jq`; a project path containing `"` or `\` round-trips
  and no longer produces a false `env name collision`.
- `llmenv update` re-seeds `~/.omp/agent/config.yml` from `config/omp.yml`, so a config
  change actually reaches an existing env (the image rebuild was previously unused).
- The agent uid/gid come from the host (`AGENT_UID`/`AGENT_GID` build args, `id -u`/`id -g`
  at runtime) instead of a hardcoded 501/20. They are part of the image tag.
- Missing host tools are reported by name (`jq`, `expect`, `security`, `shasum`) instead of
  surfacing later as `could not start the container`.
- The hidden prompt restores terminal echo if the read is interrupted.
- `llmenv --help` exits 0; the no-argument usage still exits 1.

### Changed

- Base image pinned: `debian:bookworm-slim@sha256:e67eead…ce0e`.
- Requirements now list `jq` and `expect`.

## [0.1.0] - 2026-12-10

First working version.

### Added

- `llmenv up` — build the image if needed, create or start the project's container, inject
  secrets, and open a login shell at the project root. Trailing arguments run one command
  instead of a shell, with the child's exit status propagated.
- `llmenv down` — stop the container, keeping home directory, image and workspace.
- `llmenv rm [-f]` — delete the container, its env home directory, and its keychain entries.
- `llmenv secrets` / `secrets set KEY` / `secrets rm KEY` — per-env secrets stored in the
  login keychain under `ranmerc/llmenv/<env>`.
- `llmenv up --copy-secrets <env|path>` — seed a new env from another env's keychain rows.
  Missing rows only; existing rows are kept and reported. Paths resolve through the git
  toplevel, env ids are accepted with or without the `llmenv-` prefix.
- `llmenv update` — recreate the env's container on the image built from the current
  `Containerfile`/`config/omp.yml`. Builds the image if missing, does nothing when already
  current, and exits 0 with a message when the env has no container. Home and keychain are
  preserved; the container rootfs is replaced.
- `Containerfile` — Debian bookworm-slim base, git/gh/jq/rg/fd/tmux/openssh/python3/
  build-essential, pinned omp Linux arm64 binary, uid 501 gid 20 to match the host user.
- `config/omp.yml` — vendored sandbox omp config (opencode-go default model, auto-update off).
- Project workspace mounted at its identical absolute path; only `<env home>` is shared with
  the host. No host `~/.omp`, `~/.ssh`, or gh config is mounted.
- SSH key injected as a base64 keychain entry into the container's `/run/secrets` tmpfs at
  every `up`, used via `GIT_SSH_COMMAND` with `IdentitiesOnly=yes`. No agent forwarding.

### Changed

- `git-user-name` and `git-user-email` prompts echo normally; only key material
  (`opencode-api-key`, `gh-token`, `git-ssh-key`) is typed hidden. All five are still
  stored per-env in the keychain.
- `up` no longer rebuilds the image for an existing container. If the image tag from the
  current `Containerfile`/`config/omp.yml` differs from the container's, it prints the diff
  and keeps running the old image; `llmenv update` is the explicit migration.
- Secrets no longer travel through `container exec -e`. `up` writes them to
  `/run/secrets/env` in the container's tmpfs and `/etc/profile.d/llmenv.sh` sources it on
  login, so no key appears in host argv, `ps`, or the terminal tab title. The SSH key
  follows the same path.
