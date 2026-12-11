# TEST.md — manual test cases

No test code. These are the cases that must hold, how to run them without fooling
yourself, and how to leave the machine as you found it.

Every case assumes:

- `container system status` reports `running`; otherwise `container system start`.
- A kernel is installed (`container system kernel set --recommended`). Without it,
  container starts hang with no error.
- `llmenv/base:<sha>` exists, or the first `up` builds it (~4 min).
- Test in throwaway directories, never in a repo you care about.
- Read keychain rows by name. Never echo a secret value into a terminal you'll keep.

---

## 0. Fixtures

```
mkdir -p /tmp/proj-src /tmp/proj-dst
git -C /tmp/proj-src init -q -b main
git -C /tmp/proj-dst init -q -b main
ssh-keygen -t ed25519 -N '' -f /tmp/llmenv-test-key -q
```

Seed the source env (accounts live under service `ranmerc/llmenv/llmenv-proj-src`):

```
S=ranmerc/llmenv/llmenv-proj-src
security add-generic-password -U -s "$S" -a opencode-api-key -w 'sk-src'
security add-generic-password -U -s "$S" -a gh-token       -w 'ghp-src'
security add-generic-password -U -s "$S" -a git-ssh-key    -w "$(base64 < /tmp/llmenv-test-key | tr -d '\n')"
security add-generic-password -U -s "$S" -a git-user-name  -w 'Source User'
security add-generic-password -U -s "$S" -a git-user-email -w 'src@example.com'
```

Beware: `/tmp` is a symlink to `/private/tmp`. `project_root` records the resolved path,
so `meta.json` will show `/private/tmp/proj-dst`. That is expected.

---

## 1. Environment identity

| ID | Case | Steps | Expected |
|---|---|---|---|
| LV-1 | Name from git root | `cd /tmp/proj-dst && mkdir -p a/b && cd a/b && llmenv up -- pwd` | env `llmenv-proj-dst`, `pwd` = `/private/tmp/proj-dst`, not `a/b` |
| LV-2 | Name from non-repo dir | `mkdir /tmp/plain && cd /tmp/plain && llmenv secrets` | service `ranmerc/llmenv/llmenv-plain` |
| LV-3 | Basename collision | `mkdir /tmp/one/proj /tmp/two/proj`, `up` in the first, then in the second | second exits 1: `env name collision … belongs to …` |
| LV-4 | Sanitisation | project dir `my repo!` | env `llmenv-my-repo-` trimmed to `llmenv-my-repo` |

---

## 2. Secrets

| ID | Case | Steps | Expected |
|---|---|---|---|
| LV-5 | Fresh listing | `llmenv secrets` in a new project | five accounts, all `missing` |
| LV-6 | First-run prompts | `llmenv up` in a TTY with nothing seeded | prompts in `ACCOUNTS` order; `opencode-api-key`, `gh-token`, `git-ssh-key` do **not** echo; `git-user-name`, `git-user-email` do |
| LV-7 | Non-TTY missing | `llmenv up -- true </dev/null` | exit 1, `secret '<account>' missing … stdin is not a TTY`, no container created |
| LV-8 | Set from stdin | `printf 'x\n' \| llmenv secrets set gh-token` | `stored ranmerc/llmenv/<env>:gh-token` |
| LV-9 | Empty refused | `printf '\n' \| llmenv secrets set gh-token` | exit 1, `empty value refused`, row unchanged |
| LV-10 | Delete | `llmenv secrets rm gh-token` | row gone; `llmenv secrets` shows `missing` |
| LV-11 | Rotation, no recreate | change `gh-token`, run `llmenv up -- sh -c 'echo $GH_TOKEN'` on the **existing** container | new value; container not recreated |
| LV-12 | Strict scoping | `llmenv secrets` in two projects | disjoint services; no shared row |
| LV-13 | Multiline stored as hex | `security add-generic-password … -w "$(base64 < /tmp/llmenv-test-key)"` (8 lines), then read with `-w` | returns hex (`61475673…`), not base64 — this is why the key must be single-line |
| LV-14 | Locked keychain | from an SSH session with the login keychain locked | exits 1 with a lock message; never hangs on a prompt |

---

## 3. `--copy-secrets`

| ID | Case | Steps | Expected |
|---|---|---|---|
| LV-15 | Fresh copy | `cd /tmp/proj-dst && llmenv up --copy-secrets /tmp/proj-src -- true` | five `copied … from llmenv-proj-src`, no prompts, exit 0 |
| LV-16 | Merge keeps existing | delete `gh-token` on dest, re-run LV-15 | four `keeping existing …`, one `copied gh-token …` |
| LV-17 | Env id without prefix | `--copy-secrets proj-src` | resolves `llmenv-proj-src` |
| LV-18 | `=` form | `--copy-secrets=llmenv-proj-src` | same as LV-15 |
| LV-19 | Source same as dest | `--copy-secrets .` inside the dest | exit 1, `source and destination are the same env` |
| LV-20 | Bad path | `--copy-secrets /tmp/nope` | exit 1, `no such directory: /tmp/nope` |
| LV-21 | Empty source | source service has no rows | exit 1, `no secrets stored for llmenv-x` |
| LV-22 | Source missing one account | delete `gh-token` at the source, dest without it | copied four; then prompt, or exit 1 naming `gh-token` when non-TTY |
| LV-23 | Home is not copied | after LV-15, inspect `~/.llmenv/envs/llmenv-proj-dst/home/.omp` | fresh `config.yml`, no source sessions |
| LV-24 | Args after flag | `--copy-secrets /tmp/proj-src -- echo hi` | prints `hi`; flags before `--`, command after |

---

## 4. Container behaviour

| ID | Case | Steps | Expected |
|---|---|---|---|
| LV-25 | Create is fast | second project, image cached | `up` → shell in ≤ 3 s |
| LV-26 | Workdir | `llmenv up -- pwd` | identical absolute path to the host project root |
| LV-27 | User | `llmenv up -- id -u; id -g` | the host's `id -u`/`id -g` (501/20 on the reference Mac); `$HOME` = `/home/agent` |
| LV-28 | Isolation | `ls /home/agent`, check for host dotfiles | no host `~/.omp`, `~/.ssh`, gh config; only what the env wrote |
| LV-29 | SSH key | `ls -l /run/secrets/id_ed25519`, `ssh-keygen -y -f …` | mode `0400`, parseable, public key equals `/tmp/llmenv-test-key.pub` |
| LV-30 | Key re-injected | `llmenv down && llmenv up -- ls -l /run/secrets` | key present again (tmpfs is wiped by stop) |
| LV-31 | git identity | `llmenv up -- git config --global user.name` | the stored value, not `root`/host value |
| LV-32 | git https helper | `llmenv up -- git config --global --get-regexp credential` | `credential.https://github.com.helper = !/usr/bin/gh auth git-credential` |
| LV-33 | omp present | `llmenv up -- omp --version` | pinned version from the image, not the host's brew build |
| LV-34 | omp config | `cat /home/agent/.omp/agent/config.yml` | `modelRoles.default: opencode-go/deepseek-v4.1-flash`, `update.auto: false` |
| LV-35 | omp auth path | `llmenv up -- omp -p 'hi'` with a dummy `OPENCODE_API_KEY` | reaches the API and fails authentication (proves env var wiring), non-zero exit |
| LV-35a | No secrets in host argv | start `llmenv up -- sh -c 'sleep 5'` in the background, then `ps -axo command \| grep -E 'OPENCODE_API_KEY=\|GH_TOKEN='` | zero matches; the `container exec` line shows only `-w` and `-e HOME` |
| LV-35b | Tab title | inspect the terminal title while the session runs | shows `container exec … -w <project>`, no key material |
| LV-35c | Secret file | `ls -l /run/secrets/env` | `0400`, uid `$(id -u)`, contains `OPENCODE_API_KEY`, `GH_TOKEN`, `GIT_SSH_COMMAND`; no trailing shell metacharacters broken by quoting (values with spaces survive) |
| LV-35d | Re-injected after stop | `down`, then `up -- sh -c 'echo ${GH_TOKEN}'` | value present again (tmpfs was wiped) |
| LV-36 | Exit code passthrough | `llmenv up -- sh -c 'exit 7'; echo $?` | `7` |
| LV-37 | Piped, no hang | `llmenv up -- omp -p 'list files' \| cat` | no TTY allocated, terminates |
| LV-38 | Quoting | `llmenv up -- bash -c 'echo "nested $((1+1))"'` | `nested 2` |
| LV-39 | Concurrency | two `llmenv up -- sh -c 'sleep 2; echo A/B'` in parallel | both print, both exit 0 |
| LV-40 | Persistence | `down` then `up`, inspect `.omp` config and gitconfig | preserved |
| LV-41 | `rm` | after `llmenv rm -f`: `container list`, `ls ~/.llmenv/envs`, keychain lookups | container gone, env dir gone, five rows gone; workspace and image untouched |
| LV-42 | Usage errors | `llmenv`, `llmenv bogus`, `llmenv down` with no env | exit 1, exit 1, exit 0 with `does not exist` |

## 4b. `llmenv update`

Simulate drift by creating the container from an older tag, e.g. `llmenv/base:c74cc9fd`,
with the same name/mounts, then resetting the container after each case.

| ID | Case | Steps | Expected |
|---|---|---|---|
| LV-43 | `up` warns on drift | container on old tag, run `llmenv up -- true` | prints `image changed (old -> new); run llmenv update`; still starts the old container |
| LV-44 | Update adopts | `llmenv update` | prints `updating <env>: old -> new`, then `updated …`; container reference is now the new tag |
| LV-45 | No-op when current | `llmenv update` again | `already on <tag>; nothing to update`, exit 0, container not recreated (same PID/start time) |
| LV-46 | No container | `container rm -f <env>`, then `llmenv update` | `no container to update; run llmenv up`, exit 0, no container created |
| LV-47 | Home preserved, rootfs dropped | before update: `echo keep > ~/.llmenv/envs/<env>/home/marker.txt` and `container exec <env> touch /tmp/local-file`; after update check both | `marker.txt` intact; `/tmp/local-file` gone |
| LV-48 | Secrets preserved | `llmenv secrets` before/after update | all five still `set`; next `up` injects them (`echo $GH_TOKEN`) |
| LV-49 | No force flag | `llmenv update -f` | exit 1, `usage: llmenv update` |

---

## 4c. Hardening (0.2.0)

| ID | Case | Steps | Expected |
|---|---|---|---|
| LV-50 | No secret on host argv | put a fake `security` on `PATH` that logs `$*` and prompts (see §4c harness), then `printf 'sekret value\n' \| llmenv secrets set gh-token` | exit 0, `grep -c sekret` on the log = 0, the last line ends with `-w`, value stored once |
| LV-51 | Long value chunked | `llmenv secrets set git-ssh-key` with a 576-char base64 key | `security find-generic-password -s <svc> -a git-ssh-key.0 -w` = `6`, rows `.1`…`.6` exist, `up` gives a 432-byte parseable key |
| LV-52 | Short value clears chunks | set `git-ssh-key` to `abc` after LV-51 | plain row `abc`; `.0`…`.6` all gone |
| LV-53 | Corrupt key refused | set `git-ssh-key` to `abc`, then `llmenv up -- true` | exit 1, `does not decode to a private key`; `/run/secrets/id_ed25519` unchanged |
| LV-54 | `rm` needs `-f` off-TTY | `printf '' \| llmenv rm` | exit 1, `refusing to delete a non-TTY session without -f`; env dir and keychain rows intact |
| LV-55 | Dead service never wipes | stub `container` on `PATH` (`#!/bin/sh\nexit 1`), then `llmenv rm -f` and `llmenv down` | both exit 1 with `could not start the container service`; env dir still there |
| LV-56 | Quoted project path | `mkdir '/tmp/weird "q"\b'`, run `llmenv secrets` twice there | both exit 0 (no false collision); `meta.json` round-trips the path |
| LV-57 | Host uid/gid baked in | `container build -t probe --build-arg AGENT_UID=1234 --build-arg AGENT_GID=1234 -f Containerfile . && container run --rm probe id -u` | `1234` |
| LV-58 | Config refresh | append `# drift` to `config/omp.yml`, `llmenv update`, `cmp config/omp.yml ~/.llmenv/envs/<env>/home/.omp/agent/config.yml` | identical; revert and `update` again |
| LV-59 | Missing host tool | `PATH` with only `container`/`id` symlinks, run `llmenv secrets` | exit 1, `required host tool 'jq' not found` |
| LV-60 | Help exits 0 | `llmenv --help >/dev/null; echo $?` | `0` |
| LV-61 | Echo restored | Ctrl-D (or Ctrl-C) at a hidden `secrets set` prompt, then `stty -a \| tr ' ' '\n' \| grep -cx -- -echo` | `0` |

§4c harness for LV-50:

```
T=$(mktemp -d); mkdir -p "$T/bin"
cat > "$T/bin/security" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_LOG"
case $1 in
  find-generic-password) exit 1 ;;
  add-generic-password)
    printf 'password data for new item: '; IFS= read -r p
    printf 'retype password for new item: '; IFS= read -r q
    [ "$p" = "$q" ] || exit 1
    printf '%s\n' "$p" >> "$FAKE_LOG.value"; exit 0 ;;
esac
exit 0
SH
chmod +x "$T/bin/security"
```

---

## 5. How to test properly

- **TTY prompts**: `script -q /dev/null …` and `expect` both race — the byte arrives before
  `stty -echo` runs, so a hidden value appears echoed and you conclude the wrong thing.
  Wait for the prompt, then sleep ~0.3 s, then send. The echo difference is the assertion.
- **Exit codes**: never read `$?` after a pipeline. Use `cmd; echo $?` or
  `${PIPESTATUS[0]}` in bash.
- **Non-TTY behaviour**: `</dev/null`, not a terminal, otherwise the interactive path runs.
- **Secrets in logs**: assert on `llmenv secrets` status and row existence, not on values.
  When you must compare, compare hashes.
- **KeychainRows**: after a test, check both the used service and any typo service you may
  have written to — a wrong `-s` value leaves a row that no `llmenv rm` will find.
- **Container IDs**: `container list --all --format json` is the truth; `llmenv` derives
  names locally and will not see a container created under a different name.
- **Do not `rm` envs you did not create.** `ls ~/.llmenv/envs` before cleanup; real work
  may live there.

---

## 6. Cleanup

```
cd /tmp/proj-dst && llmenv rm -f
cd /tmp/proj-src && llmenv rm -f
for a in opencode-api-key gh-token git-ssh-key git-user-name git-user-email; do
  security delete-generic-password -s ranmerc/llmenv/llmenv-proj-src -a "$a" 2>/dev/null
done
rm -rf /tmp/proj-src /tmp/proj-dst /tmp/plain /tmp/one /tmp/two /tmp/llmenv-test-key*
```

Verify:

```
container list --all --format json | jq -r '.[].configuration.id'
ls ~/.llmenv/envs
security find-generic-password -s ranmerc/llmenv/llmenv-proj-src 2>&1 | head -1
```

Expected: no test container ids, only real envs under `~/.llmenv/envs`, and
`The specified item could not be found`. Keep the built image — it is a cache, not state.

---

## 7. Known failure modes seen once

- **Wedged runtime**: interrupting `container run`/`start` mid-boot leaves that container's
  helper stuck. Later starts hang with no output and `vminitd.log` stays empty. Fix:
  `pkill -f container-runtime-linux`, or `container rm -f <name>` and `llmenv up` again.
- **Kernel missing**: `container system start --enable-kernel-install` may not install it.
  Check `~/Library/Application Support/com.apple.container/kernels/`; use
  `container system kernel set --recommended`.
- **Image tag drift**: `llmenv/base:<sha>` is keyed on `Containerfile` + `config/omp.yml`
  content. Editing either triggers a rebuild on the next `up`; existing containers keep
  running the old image until `rm`. This bit once: a container created before
  `/etc/profile.d/llmenv.sh` existed still receives secrets through the old path (and leaks
  them in argv) until it is recreated.
