# Changelog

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
