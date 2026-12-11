# llmenv — a disposable, persistent Linux sandbox for coding agents on Apple containers

Personal tool. One long-lived Linux container per project, backed by Apple's `container`
(1.7.1, macOS 27). Enter it with a shell, run `omp`, and it feels local. Tear it down in
a second, keep the workspace, keep nothing else.

## Non-goals

- No nested containers (`--virtualization` needs M3+; this host is an M1).
- No host-agent forwarding, no host `~/.omp`, `~/.ssh`, `~/.config/gh` mounts.
- No per-project Dockerfiles, no compose, no multi-host, no allowlist proxy.
- No `ls`, `logs`, `run`, `build`, `commit` verbs. `container ls|logs` covers inspection.

## Frozen CLI

Four verbs. `up` is the entry point; there is no separate `ex`/`omp`/`sh`.

| Command | Behaviour |
|---|---|
| `llmenv up [args…]` | Ensure image → ensure env → create or start container → inject secrets → shell at project root. With `args`: run them instead, non-interactive, exit with their status. |
| `llmenv up --copy-secrets <env\|path>` | Before starting, merge any missing secret rows from another env into this one. Existing rows are kept and reported; source may be a path (git toplevel) or an env id. |
| `llmenv down` | `container stop`. Keeps container, home, image. No-op if already stopped/missing. |
| `llmenv update` | Recreate this env's container on `image_tag`. Builds the image if missing, no-op when already current, exits 0 with a message when there is no container. Home and keychain kept except `~/.omp/agent/config.yml`, which is re-seeded from `config/omp.yml`; the container rootfs (installed packages, `/tmp`, `/opt`) is discarded. |
| `llmenv rm [-f]` | Stop, delete container, delete `~/.llmenv/envs/<name>`. Image and workspace untouched. Requires a TTY to confirm unless `-f`; refuses when the container service is unavailable. |
| `llmenv secrets` | List the five account names and whether each is set. Never prints values. |
| `llmenv secrets set KEY` | `security add-generic-password -U … -w` (hidden prompt, no value on argv). |
| `llmenv secrets rm KEY` | `security delete-generic-password`. |

Rules:

- **Project root** = `git rev-parse --show-toplevel` when inside a repo, else `$PWD`.
- **Env name** = `llmenv-<basename of project root>`, chars outside `[A-Za-z0-9_.-]` → `-`.
  There is no `--name`. If `meta.json` records a different root for that name, error out.
- **TTY**: pass `-i -t` only when stdin *and* stdout are TTYs.
- **Exit codes**: 0 ok, 1 usage/env error, otherwise the child command's code.
- **Output**: silent on success unless something was created (`created llmenv-foo at
  /Users/ranmerc/Documents/projects/llmenv`). All diagnostics to stderr.

## Keychain

Keychain: default `login.keychain-db`, unlocked for the GUI login session. Strict
per-env scoping — one service per env, five fixed accounts.

- service: `ranmerc/llmenv/<env name>`
- accounts: `opencode-api-key`, `gh-token`, `git-ssh-key`, `git-user-name`, `git-user-email`

Rendered as `ranmerc/llmenv/personal-site:gh-token`. Read with
`security find-generic-password -s 'ranmerc/llmenv/<env>' -a <account> -w`.

Write: `security add-generic-password -U -s 'ranmerc/llmenv/<env>' -a <account> -w`
(prompt form; `-U` upserts). The value is fed to that prompt over a pty, so it never
appears in `security`'s argv. The prompt buffer is 128 bytes, so values longer than 100
bytes are stored as `<account>.1`…`<account>.N` with the chunk count in `<account>.0`,
written last. Delete: `security delete-generic-password -s … -a …` for the plain row plus
every chunk row.

No `default` service, no inheritance, no copy. A new env prompts for all five accounts on
first `up`. `llmenv secrets` is env-relative: it resolves the env from the current project
root, so there is no way to touch another env's secrets without `cd`. `llmenv rm` deletes
every `ranmerc/llmenv/<env>` row along with the container and env dir.

On first `up` for a new env, missing accounts are prompted for. Key material
(`opencode-api-key`, `gh-token`, `git-ssh-key`) is typed hidden; `git-user-name` and
`git-user-email` echo normally. A non-interactive `up -- cmd` with a missing account
exits 1 naming the account.

If `security` reports `errSecInteractionNotAllowed` (keychain locked, e.g. from an SSH
session), `up` exits 1 asking to unlock the login keychain; it never retries or blocks on
a prompt it cannot show.

`git-ssh-key` holds the OpenSSH private key **base64-encoded, single line** (`-w` prompts
read one line, so multiline values cannot be pasted raw). It is decoded straight into the
container's `/run/secrets`, never written to host disk:

Caveat recorded deliberately: the prefix is a namespace, not an access-control boundary.
Items created by `security` trust `/usr/bin/security`, so any process running as you can
read them through the CLI. The value of Keychain here is encryption at rest and no
plaintext file — not isolation from your own session.

## Container

Created with, approximately:

```
container run -d --name llmenv-<n> --init --cpus 4 --memory 8G \
  --mount type=bind,source=<project root>,target=<project root> \
  --mount type=bind,source=$HOME/.llmenv/envs/<n>/home,target=/home/agent \
  --tmpfs /run/secrets \
  llmenv/base:<sha8>
```

Only what is genuinely per-invocation lives here. `USER`, `CMD` and the reaping init are
image/runtime concerns: the Containerfile ends with `USER agent` and
`CMD ["sleep", "infinity"]`, and `--init` supplies PID 1 (signal forwarding + reaping, so
exec'd children don't accumulate as zombies and `stop` doesn't wait out a timeout).
`--cpus`/`--memory` are the only policy knobs, and they stay on the command line.

- Image user `agent`, uid/gid equal to the host user's `id -u`/`id -g` (build args
  `AGENT_UID`/`AGENT_GID`; also part of the image tag; files land with correct ownership
  through the bind mount). `HOME=/home/agent`.
- Workspace is mounted at its **identical absolute path** inside the container, so omp
  session directories, git worktrees and absolute paths agree on both sides.
- `/run/secrets` is tmpfs. At every `up` the base64 SSH key is decoded as root into
  `/run/secrets/id_ed25519`, `0400 agent` (host uid/gid). It vanishes when the container
  stops and is re-injected on next `up`.
- Everything else is container-local. No host `$HOME` mount, ever.

Injected into tmpfs at `up`, never through `container exec -e` (which would expose the
value in host argv and the terminal title):

| File in `/run/secrets` | Contents | Consumed by |
|---|---|---|
| `env` (0400, host uid) | `OPENCODE_API_KEY`, `GH_TOKEN`, `GIT_SSH_COMMAND` | `/etc/profile.d/llmenv.sh` in the image, sourced by every login shell |
| `id_ed25519` (0400, host uid) | decoded private key | `GIT_SSH_COMMAND` from `env` |

Both files are written via stdin by root and vanish when the container stops; each `up`
re-injects them, so rotating a secret needs no recreate. `container exec` itself carries
only `-e HOME=/home/agent` — nothing secret is ever in host argv, `ps`, or the tab title.

`gh auth setup-git` runs once at create with `GH_TOKEN` sourced from `/run/secrets/env`, so
https push uses the env token. Git identity is written into the env's gitconfig at create
from `git-user-name` / `git-user-email`.

## Image

Single shared image, tag `llmenv/base:<sha8 of Containerfile+omp pin>`. Built with
`container build` (the plugin ships with 1.7.1). `up` rebuilds when the image is missing
or its `llmenv.config-sha` label differs from the current hash.

- Base: `debian:bookworm-slim` pinned by digest.
- Packages: git, git-lfs, ca-certificates, curl, jq, ripgrep, fd-find, unzip, less,
  procps, tmux, openssh-client, python3, build-essential, sudo (NOPASSWD for `agent`).
- gh: official GitHub apt repo, version pinned.
- omp: `omp-linux-arm64`, pinned version + sha256 from the upstream release (host brew is
  18.20.0; upstream currently 19.4.10 — pin whatever is current at build time and record
  it). Binary at `/usr/local/bin/omp`, mode 0555, owned by root so in-container
  self-update fails harmlessly.
- `/home/agent` exists in the image with the host user's uid/gid, then is shadowed by the
  bind mount.
- `/etc/profile.d/llmenv.sh` sources `/run/secrets/env` when present, so login shells get the
  injected secrets without any `-e` on `container exec`.
- Image ends with `USER agent` and `CMD ["sleep", "infinity"]`; the container is started
  with `--init`, which provides PID 1 for signal forwarding and child reaping. No `tini`
  package — `--init` already does that.

## omp config inside the env

Vendored `config/omp.yml`, copied to `<env home>/.omp/agent/config.yml` **only on first
create**, never overwritten afterwards. Host `~/.omp` is never read.

```yaml
modelRoles:
  default: opencode-go/deepseek-v4.1-flash
update:
  auto: false
```

Credentials live in `<env home>/.omp`, so `down`/`up` preserves them and `rm` destroys
them. There is no `omp auth export`/`import` step anywhere.

## Host state

```
~/.llmenv/
  envs/<name>/
    meta.json     # project root, created_at, config sha, uid/gid
    home/         # /home/agent: omp config, sessions, gitconfig, shell history
```

Keychain holds all secrets; nothing secret on disk.

## Lifecycle

```mermaid
stateDiagram-v2
  [*] --> absent
  absent --> running: llmenv up
  running --> stopped: llmenv down
  stopped --> running: llmenv up
  running --> running: llmenv update
  stopped --> running: llmenv update
  running --> absent: llmenv rm
  stopped --> absent: llmenv rm
```

Multiple agent sessions = run `llmenv up` in N terminals. Same container, same env home,
N independent `omp` processes.

## Repo layout

```
bin/llmenv          POSIX sh (host bash is 3.2; no bash-4 syntax)
Containerfile
config/omp.yml
PLAN.md
```

Installed by symlinking `bin/llmenv` into `~/.local/bin`.

## Implementation order

1. `container system start` then `container system kernel set --recommended` (the kernel
   is not installed by default; `--enable-kernel-install` on `start` did not do it here).
2. `Containerfile` + `config/omp.yml`; `container build`; verify `omp --version`, `gh --version`.
3. `bin/llmenv`: `project_root`, `env_name`, image-ensure, keychain helpers.
4. `up` create path: env dirs, config seed, container create, ssh injection, git identity,
   `gh auth setup-git`.
5. `up` exec path: shell vs args, TTY detection, exit-code passthrough.
6. `down`, `rm`, `secrets`.
7. README stub with the four commands and the keychain account table.

## Verification

1. `llmenv up` on this repo → shell prompt, `pwd` equals project root, `id -u` equals the
   host's `id -u`.
2. `omp -p "print the value of pwd"` inside → exit 0, model resolves from opencode-go.
3. `llmenv up -- omp -p "list files"` from the host, piped to `cat` → no TTY hang.
4. `gh auth status`, `ssh -T git@github.com` inside → authenticated as the configured account.
5. Two `llmenv up` shells at once → both alive, omp sessions do not clobber each other.
6. `llmenv down` then `llmenv up` → omp session/history and gitconfig survive; ssh key re-injected.
7. `llmenv rm` → container and env dir gone; image and repo intact; `llmenv up` recreates
   from cache in seconds.
8. `llmenv secrets` on two different projects → disjoint services, no shared rows.
9. `llmenv secrets set gh-token` with a dummy value → next `up` sees it (no recreate
   needed); `llmenv secrets rm gh-token` clears it.
10. Cleanup after testing: `llmenv rm -f` every test env, delete every
    `ranmerc/llmenv/*` test row, and remove the test image. Nothing is left running or
    stored.

## Known risks

- **virtiofs**: large repos and file watching are slower than native, and inotify over
  virtiofs is not always reliable; watch for missed changes in omp's file watcher.
- **Shared env home**: concurrent omp processes share `~/.omp` (sqlite WAL). Should hold;
  if it doesn't, the escape hatch is a per-shell `omp --profile`.
- **uid**: taken from the host (`AGENT_UID`/`AGENT_GID`, part of the image tag), so a
  different host user builds their own image. Debian's gid 20 (`dialout`) forces
  `groupadd -o`; the numeric gid is what the bind mount uses.
- **No nested containers**: agent cannot run docker inside the sandbox.
- **First run is slow**: kernel download + image build; every later `up` is a container
  start (~1–3 s).
- **Wedged runtime**: interrupting `container run`/`start` mid-boot (Ctrl-C, or a killed
  client) can leave that container's runtime helper stuck; every later start of it hangs
  with no error and empty `vminitd.log`. Recovery: `pkill -f container-runtime-linux`, then
  let `container-apiserver` respawn, or `container rm -f <name>` and `llmenv up` again.
  A fresh container boots in under a second.
