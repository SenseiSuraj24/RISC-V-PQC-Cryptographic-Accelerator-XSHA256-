# Reproducible build/simulation environment (NOT built in the authoring session: no Docker there;
# the same steps were run by hand and are what the CI workflow executes).
#   docker build -t xsha256 .
#   docker run --rm -v "$PWD":/work -w /work xsha256 bash -lc 'git submodule update --init; make proof tb_sha tb_pcpi'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
COPY scripts/bootstrap_ubuntu.sh /tmp/bootstrap_ubuntu.sh
RUN apt-get update -qq && apt-get install -y -qq sudo git ca-certificates && bash /tmp/bootstrap_ubuntu.sh
ENV PATH=/opt/iverilog14/bin:$PATH
WORKDIR /work
