# eda:debian — dev:debian + KiCad 10, Konnect-EDA (KiCad MCP server) and tscircuit, for
# electronics work. The screen-control stack (tigervnc, xfce4, xauth, x11 tools, cua-driver)
# already comes from the Nous desktop base of default:debian, so it is not repeated here.
#
# LOCAL BUILD ONLY. Konnect-EDA's licence asks that its downloads are not passed on, so this
# image is never pushed to a registry. Build it on the Hermes host:
#   docker buildx bake --load eda-debian
FROM parent

USER root

# KiCad 10: trixie only ships 9.0.x and Konnect needs 10, so take it from Debian testing
# (forky) with apt pinning. Only kicad's own dependency closure is pulled from forky, but
# that includes newer libc6, libstdc++ and python3 (~100 upgraded packages). The forky source
# is removed afterwards so later `apt-get install`s in children stay on trixie. 3D models
# (kicad-packages3d, >1 GB) are left out; build with --build-arg WITH_3D=1 to add them.
ARG WITH_3D=0
RUN set -eux; \
    printf 'Types: deb\nURIs: http://deb.debian.org/debian\nSuites: forky\nComponents: main\nSigned-By: /usr/share/keyrings/debian-archive-keyring.pgp\n' \
      > /etc/apt/sources.list.d/forky.sources; \
    printf 'Package: *\nPin: release n=forky\nPin-Priority: 100\n' > /etc/apt/preferences.d/forky; \
    apt-get -o Acquire::Retries=3 update; \
    pkgs="kicad kicad-symbols kicad-footprints"; \
    [ "$WITH_3D" = 1 ] && pkgs="$pkgs kicad-packages3d"; \
    apt-get -o Acquire::Retries=3 install -y --no-install-recommends -t forky $pkgs; \
    rm -f /etc/apt/sources.list.d/forky.sources /etc/apt/preferences.d/forky; \
    rm -rf /var/lib/apt/lists/*; \
    kicad-cli --version

# Konnect-EDA: KiCad MCP server, one Rust binary (pinned, checksum-verified). Schematic work
# needs no running KiCad; PCB editing talks to a KiCad GUI over its IPC API, so start KiCad
# on the VNC desktop first. Run `konnect` as an MCP stdio server.
ARG KONNECT_VERSION=v0.25.0
ARG KONNECT_SHA256=dcad50cd5753d99116710c89b491c868370527f48c766d69cb8a1d70fb9a98c7
RUN set -eux; \
    cd /tmp; \
    curl -fsSL -o konnect.tar.gz \
      "https://github.com/Orchis-ai-LLC/Konnect-EDA/releases/download/${KONNECT_VERSION}/konnect-${KONNECT_VERSION}-x86_64-unknown-linux-gnu.tar.gz"; \
    echo "${KONNECT_SHA256}  konnect.tar.gz" | sha256sum -c -; \
    mkdir -p "/opt/konnect/${KONNECT_VERSION}"; \
    tar -xzf konnect.tar.gz --no-same-owner -C "/opt/konnect/${KONNECT_VERSION}"; \
    ln -s "/opt/konnect/${KONNECT_VERSION}/konnect" /usr/local/bin/konnect; \
    rm konnect.tar.gz; \
    konnect --version

# tscircuit: `tsci` (from the `tscircuit` npm package) plus the bun runtime it shells out to,
# installed from a lockfile (tscircuit/package-lock.json, copied from
# refGearPlayclockWatch/board-files) because an unlocked global install resolves to a broken mix
# of transitive versions. Projects that `npm install` use their own pinned copies first. To bump,
# refresh both files in images/eda/debian/tscircuit/ from a project that builds. npm >= 11.2x
# skips dependency install scripts unless allowed and bun's postinstall fetches its real binary,
# so allow it system-wide (otherwise a project's `npm install` leaves a bun that doesn't run).
# PyYAML is what board check scripts import.
COPY tscircuit/package.json tscircuit/package-lock.json /opt/tscircuit/
RUN set -eux; \
    npm config set allow-scripts=bun --location=global; \
    cd /opt/tscircuit; \
    npm ci; \
    npm cache clean --force; \
    ln -s /opt/tscircuit/node_modules/.bin/tsci /usr/local/bin/tsci; \
    ln -s /opt/tscircuit/node_modules/.bin/bun  /usr/local/bin/bun; \
    pip install --no-cache-dir --root-user-action=ignore PyYAML; \
    tsci --version; bun --version
