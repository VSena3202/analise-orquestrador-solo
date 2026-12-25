FROM python:3.12-bookworm@sha256:1881c05f01b230414fa4b1fc23f0ac4890a34d1ebdfddbf8e06324dc0bf02ff3
ENV DISABLE_AUTOUPDATER=1 HOME=/tmp/home
COPY --chmod=755 claude /usr/local/bin/claude
RUN git --version && useradd -u 1000 -m participant && mkdir /work /tmp/home && chown participant:participant /work /tmp/home
USER participant
WORKDIR /work
RUN claude --version | grep -F '2.1.353 ' && python --version
