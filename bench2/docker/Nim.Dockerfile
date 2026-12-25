FROM bench2-participant:latest
USER root
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    nim=1.6.10-2 valgrind=1:3.19.0-1 libc6-dbg=2.36-9+deb12u15 \
    && apt-get clean
USER participant
RUN nim --version && valgrind --version && claude --version
