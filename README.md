# hermes-workers

Docker images for [Hermes Agent](https://hermes-agent.nousresearch.com/) to run its tools in.
Each Hermes profile picks one with `terminal.docker_image`, so an agent gets the toolchain its
job needs. GitHub Actions builds them, tests them and publishes them to GHCR every week.

## Images

| Image | Built on | Adds | Published |
|---|---|---|---|
| `ghcr.io/jamesjnadeau/hermes-workers/default:debian` | `nousresearch/hermes-sandbox:desktop` | gh, Rust (rustup stable + rustfmt, clippy), sqlite3, pandoc, poppler-utils, mikefarah yq, shellcheck, make, cmake, [CodeGraph](https://github.com/colbymchenry/codegraph) (pinned, checksum-verified) | yes |
| `ghcr.io/jamesjnadeau/hermes-workers/dev:debian` | `default:debian` | git authenticates to GitHub through `gh`, using a token from the environment | yes |
| `hermes-workers/playdate:debian` | `dev:debian` | Playdate SDK, `gcc-arm-none-eabi` + newlib, WebKitGTK for the simulator | **no, local build only** ([why](#playdate)) |
| `hermes-workers/eda:debian` | `dev:debian` | KiCad 10 (from Debian testing, pinned), [Konnect-EDA](https://github.com/Orchis-ai-LLC/Konnect-EDA) KiCad MCP server (pinned, checksum-verified), tscircuit `tsci` + `bun`, PyYAML | **no, local build only** ([why](#eda)) |

All images share these traits:
- user `pn` (1000:1000), home `/var/lib/pn` (see below), `CMD ["sleep","infinity"]` and no entrypoint;
- passwordless sudo for `pn`, which only works outside Hermes: Hermes starts workers with `no-new-privileges`, so `sudo` always fails inside a Hermes session. Install what you need in the image;
- `XDG_RUNTIME_DIR=/tmp/hermes-runtime`;
- Rust in `/usr/local/rustup` and `/usr/local/cargo`, owned by uid 1000, so `cargo install` works when Hermes runs the container as your user;
- no credentials baked in (CI checks for this).

The Debian images keep everything from the Nous sandbox: the VNC/xfce desktop, `cua-driver` and Playwright Chromium in `/opt/playwright`.

**Why `pn`'s home is `/var/lib/pn`:** Hermes mounts an empty, root-owned temporary folder over
`/home` and `/root`. In a profile with `docker_run_as_host_user: true`, the agent runs as uid
1000, so a home under `/home` can't be created, and uv, npm, `git config --global` and Chromium
all fail. With the home in `/var/lib/pn` they work. `/home/pn` links there for plain `docker run`.

Each push gets three tags:
- `:<distro>`, which moves on every build;
- `:<distro>-YYYYMMDD`, for rolling back;
- `:<distro>-<short sha>`, for rolling back.

The images are built for `linux/amd64` only. Sizes: Debian about 4 GB, playdate about 5.3 GB.

## Using an image from a Hermes profile

In `hermes/profiles/<name>/config.yaml` (or the root `config.yaml`):

```yaml
terminal:
  backend: docker
  docker_image: ghcr.io/jamesjnadeau/hermes-workers/default:debian
```

For a profile that should work on GitHub, use a `dev` image and forward the token and git identity:

```yaml
terminal:
  backend: docker
  docker_image: ghcr.io/jamesjnadeau/hermes-workers/dev:debian
  docker_forward_env:
    - GITHUB_TOKEN
    - GIT_AUTHOR_NAME
    - GIT_AUTHOR_EMAIL
    - GIT_COMMITTER_NAME
    - GIT_COMMITTER_EMAIL
```

`gh` reads `GITHUB_TOKEN` (or `GH_TOKEN`), and git uses `gh` as its credential helper for
`https://github.com` and `https://gist.github.com`. **Profiles on a `default` image must not
forward `GITHUB_TOKEN`.** The image doesn't grant GitHub access; the profile does.

### Pulling and updating

```bash
docker pull ghcr.io/jamesjnadeau/hermes-workers/dev:debian
```

The floating tags move weekly. Re-pull on the host to pick up a new build. Containers Hermes
has already started keep the old image until they're recreated. To roll back, point
`docker_image` at a dated tag.

Hermes pulls a missing image itself through the docker socket proxy, so a profile can point
at an image the host doesn't have yet. This was verified on 2026-11-26 (with the since-retired `default:alpine`).
It only pulls when the image is **missing**, so use `docker pull` to refresh a floating tag the
host already has.

### One-time setup after the first publish

GHCR creates new packages as private. After CI's first push, open each package (`default`,
`dev`) under github.com/jamesjnadeau?tab=packages → Package settings → Change visibility →
Public. Then the host can pull without `docker login`.

## Why there are no Alpine images

Alpine variants (`default:alpine`, `dev:alpine`) were retired in December 2026. CodeGraph, the
code-search tool in these images, bundles a Node runtime built for glibc that doesn't run on
Alpine's musl, and nothing here needed Alpine. Profiles that used them moved to `default:debian`.
The last pushed Alpine tags stay in GHCR but are no longer rebuilt.

## CodeGraph

`default:debian` (and so `dev` and `playdate`) has `codegraph` on PATH. Agents learn to use it
from the `codegraph:codegraph` skill in the
[hermes-codegraph](https://github.com/jamesjnadeau/hermes-codegraph) Hermes plugin; add the
plugin to the profile and the one-line `SOUL.md` mention from its README. To bump it, change
`CODEGRAPH_VERSION` and `CODEGRAPH_SHA256` (the `codegraph-linux-x64.tar.gz` line of the
release's `SHA256SUMS`) in `images/default/debian/Dockerfile`.

## Playdate

Panic's [SDK license](https://play.date/dev/sdk-license/) (section 2) forbids distributing the
SDK, so `playdate:debian` is never pushed anywhere. Build it on the Hermes host. It downloads the
SDK from Panic and uses the published `dev:debian` as its parent:

```bash
docker buildx bake --load playdate-debian
scripts/test-image.sh playdate-debian
```

The result is `hermes-workers/playdate:debian`, with the SDK in `/opt/playdate-sdk`
(`PLAYDATE_SDK_PATH`) and `pdc`, `pdutil` and `PlaydateSimulator` on PATH. Re-run the build to
pick up a newer SDK, but skip the layer cache and pull a fresh parent first, or Docker reuses
the old SDK layer:

```bash
docker pull ghcr.io/jamesjnadeau/hermes-workers/dev:debian
docker buildx bake --load --no-cache playdate-debian
```

`--set playdate-debian.args.PLAYDATE_SDK_URL=...` pins a specific SDK version. The simulator can run on the inherited VNC desktop. The SDK's `setup.sh` (udev rules,
icons) isn't run, so a USB-connected Playdate isn't set up. If the build fails to fetch
`dev:debian`, the package is still private. Make it public (see above) or `docker login ghcr.io`.

CI builds this image with `INSTALL_SDK=0` and tests it without the SDK, so the Dockerfile keeps
working.

## EDA

`eda:debian` is for electronics projects. It is never pushed: Konnect-EDA's licence asks that its downloads
are not passed on. Build it on the Hermes host (it uses the published `dev:debian` as parent):

```bash
docker buildx bake --load eda-debian
scripts/test-image.sh eda-debian
```

- **KiCad 10** (`kicad`, `kicad-cli`, symbols, footprints) comes from Debian testing through apt pinning,
  because trixie only has 9.0. That upgrades libc6, libstdc++ and python3 in the image. The forky source is
  removed afterwards. 3D models are left out (>1 GB); add `--set eda-debian.args.WITH_3D=1`.
- **Konnect-EDA** is `/usr/local/bin/konnect`, an MCP stdio server. Schematic tools work headless; PCB tools
  need KiCad running on the VNC desktop with its API enabled. Bump `KONNECT_VERSION` and `KONNECT_SHA256`
  (the release asset's digest) together. 1.0 will require a free licence key (`konnect license install`).
- **tscircuit**: global `tsci` and `bun`, pinned. Projects that run `npm install` use their own pinned copies.
- Screen control (VNC, xfce4, cua-driver) is inherited from the Nous desktop base; nothing extra is installed.
- Konnect runs inside the sandbox, so a sandboxed profile cannot reach it as a Hermes `mcp_servers` entry (those
  run in the Hermes container). The agent runs `konnect` from its terminal instead.

## Building and testing locally

```bash
docker buildx bake --load publish                  # all published images
docker buildx bake --load dev-debian               # one image (builds its parents too)
scripts/test-image.sh dev-debian                   # test it
```

`scripts/test-image.sh` checks that the image keeps `sleep infinity` as its command, has no
entrypoint and contains no tokens in its env, labels, build history or config files. It then
runs the image's `test.sh` four ways:
- as root;
- as uid 1000 with an unfamiliar `HOME`;
- with Hermes's own docker flags (capabilities dropped, `no-new-privileges`, temporary folders over `/tmp`, `/run`, `/home` and `/root`) in a login shell, as root;
- the same Hermes flags and login shell, as uid 1000.

The login shell matters because Hermes takes its environment from `bash -l`, and `/etc/profile`
resets `PATH`. The images put Rust and the Playdate SDK back on `PATH` with `/etc/profile.d` scripts.

## Adding an image

See [docs/adding-an-image.md](docs/adding-an-image.md).
