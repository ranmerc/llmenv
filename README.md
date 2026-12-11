# llmenv

A disposable, persistent Linux sandbox for coding agents, backed by Apple's `container`.
One container per project. Enter it, run `omp`, tear it down. Nothing of the host's agent
config, SSH keys or GitHub session is mounted.

## Requirements

- macOS with Apple `container` (built against 1.7.1)
- `jq`, `expect`, `security`, `shasum` on `PATH` (`expect` and `security` ship with macOS;
  `jq` is not part of a stock install — `brew install jq`). `llmenv` checks for them up
  front and names the missing tool.
- One-time system setup:

  ```
  container system start
  container system kernel set --recommended
  ```

## Install

```
ln -s "$PWD/bin/llmenv" ~/.local/bin/llmenv
```

## Use

```
llmenv up              # build/start the env for this project, open a shell
llmenv up -- omp -p "fix the tests"   # run one command instead of a shell
llmenv update          # recreate the env on the image built from the current Containerfile
llmenv down            # stop it, keep everything
llmenv rm              # delete container, home dir, and its keychain entries (asks first)
llmenv rm -f           # same, without the prompt (required when stdin is not a TTY)
```

The image is built with the host user's `id -u`/`id -g` baked in (build args
`AGENT_UID`/`AGENT_GID`), so files the agent writes keep sane ownership. A different host
user gets a different image tag.

`up` never rebuilds an existing container's image. When `Containerfile` or `config/omp.yml`
changes, the next `up` prints the tag diff and keeps running the old image; `llmenv update`
builds the new image, recreates the container, and re-seeds `~/.omp/agent/config.yml` from
the repo. Home (sessions, gitconfig, installed tooling in `$HOME`) and keychain survive;
in-container installs outside `$HOME` (`/tmp`, `/opt`, apt packages) do not.

Starting a new project with another env's credentials (path or env id):

```
llmenv up --copy-secrets ../old-project
llmenv up --copy-secrets llmenv-old-project
```

Only missing rows are copied; anything already present is kept and reported. The new env
gets its own home, config and sessions — just the secrets move.

Multiple agent sessions: run `llmenv up` in as many terminals as you like. Same container,
same home, independent `omp` processes.

First `up` builds the image (a few minutes: apt, gh, omp). Every later `up` starts the
container in 1–2 s. `up` rebuilds only when `Containerfile` or `config/omp.yml` changes.

## Secrets

Strictly per-env, in the login keychain, service `ranmerc/llmenv/<env>`. The env name is
`llmenv-` plus the basename of the project root (git toplevel, else `$PWD`).

| Account | Injected as |
|---|---|
| `opencode-api-key` | `OPENCODE_API_KEY` |
| `gh-token` | `GH_TOKEN` (+ `gh auth setup-git` at create) |
| `git-ssh-key` | `/run/secrets/id_ed25519` in container tmpfs, via `GIT_SSH_COMMAND` |
| `git-user-name` | env gitconfig `user.name` |
| `git-user-email` | env gitconfig `user.email` |

`git-ssh-key` is stored base64-encoded on a single line. Generate it, then paste at the
prompt:

```
base64 < ~/.ssh/id_ed25519 | tr -d '\n' | pbcopy
llmenv secrets set git-ssh-key       # paste, press enter
```

Values reach the keychain through `security`'s own hidden prompt, never its argv, so they
never show up in `ps`. That prompt truncates at 128 bytes, so longer values (a base64 RSA
key) are split across keychain rows `<account>.1`…`<account>.N`, with the chunk count in
`<account>.0`. `secrets`, `secrets rm`, `up --copy-secrets` and the injected env file all
see the whole value; you only need to know this if you inspect the keychain by hand.

On first `up` a new env prompts for any missing account; key material is typed hidden,
`git-user-name` / `git-user-email` echo normally. To rotate:

```
llmenv secrets            # which accounts are set for this project
llmenv secrets set gh-token
llmenv secrets rm gh-token
```

Changing a value takes effect on the next `up`; no recreate needed.

Secrets reach the sandbox through a tmpfs file (`/run/secrets/env`, sourced by login
shells), never through `container exec -e`, so they do not appear in `ps` or the terminal
tab title.

## Tests

Manual cases, fixtures and cleanup: `TEST.md`.
