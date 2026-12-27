# Pinned toolchain for bedrock-ip. Usage:
#   docker build -t bedrock-ip .
#   docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/work" bedrock-ip make
#
# Keep OSS_CAD_DATE in step with .github/workflows/ci.yml. Before moving it, run
# `make fpga`: the 2026-12-26 build's nextpnr crashes on every Gowin design
# (https://github.com/YosysHQ/nextpnr/issues/2047).
FROM ubuntu:24.04

ARG OSS_CAD_DATE=2026-12-16
ARG OSS_CAD_SHA256=52d40f6797973d3a07b9f3575e3298188a917503537171ba45fbaa7349e757dc

# cocotb embeds Python in the simulator, so it needs the shared libpython.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        build-essential ca-certificates curl git \
        libpython3.12t64 python3-venv \
 && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL -o /tmp/oss-cad-suite.tgz \
        "https://github.com/YosysHQ/oss-cad-suite-build/releases/download/${OSS_CAD_DATE}/oss-cad-suite-linux-x64-$(echo "${OSS_CAD_DATE}" | tr -d -).tgz" \
 && echo "${OSS_CAD_SHA256}  /tmp/oss-cad-suite.tgz" | sha256sum -c - \
 && tar -xzf /tmp/oss-cad-suite.tgz -C /opt \
 && rm /tmp/oss-cad-suite.tgz

COPY requirements.txt /tmp/requirements.txt
RUN python3 -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir -r /tmp/requirements.txt

# HOME must be writable when the container runs as an arbitrary user.
ENV HOME=/tmp PATH=/opt/venv/bin:/opt/oss-cad-suite/bin:$PATH
WORKDIR /work
CMD ["make"]
