# syntax=docker/dockerfile:1.7
# Commit image for Nabla's archive-loader fuzz targets (see mayhem/build.sh for what is built and why).
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
ARG SOURCE_DATE_EPOCH
ARG SANITIZER_FLAGS
ARG COVERAGE_FLAGS=
ARG MAYHEM_JOBS=

# System libraries upstream would otherwise take from submodules: zlib, bzip2 (archive codecs),
# Imath (half type in nbl/builtin/hlsl), glm, Boost.Preprocessor (headers only).
USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends \
        zlib1g-dev libbz2-dev libimath-dev libglm-dev libboost-dev \
 && rm -rf /var/lib/apt/lists/*

# Header-only submodules apt lacks, pinned to the commits upstream's 3rdparty/ gitlinks record
# (SPEC §6.2 item 19): greg7mdp/gtl (phmap) and Devsh-Graphics-Programming/BLAKE3 (blake3.h).
ARG GTL_COMMIT=6ad66cd6d3824128300f78aeeffc54294e147bc7
ARG GTL_SHA256=97020c4e0c4c1215c49c098af90d1b02d58e36331b0ad3f63d7b7c668b1e2e68
ARG BLAKE3_COMMIT=79d84e6d395ec76d9f2d0bcab3013e71fa445478
ARG BLAKE3_SHA256=97a3a204155ac7658c0aa695cf195177cef1508738dc20f8e970e83e720ec7c5
RUN set -e; \
    fetch() { d="$1"; url="$2"; sum="$3"; mkdir -p "$d/src"; \
      curl -fsSL -o /tmp/dep.tgz "$url"; echo "$sum  /tmp/dep.tgz" | sha256sum -c -; \
      tar -xzf /tmp/dep.tgz --strip-components=1 -C "$d/src"; rm -f /tmp/dep.tgz; chmod -R a+rX "$d"; }; \
    fetch /opt/toolchains/deps/gtl-6ad66cd https://github.com/greg7mdp/gtl/archive/${GTL_COMMIT}.tar.gz ${GTL_SHA256}; \
    fetch /opt/toolchains/deps/blake3-79d84e6 https://github.com/Devsh-Graphics-Programming/BLAKE3/archive/${BLAKE3_COMMIT}.tar.gz ${BLAKE3_SHA256}
USER mayhem

WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
