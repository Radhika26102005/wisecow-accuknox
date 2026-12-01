FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
# cowsay and fortune install into /usr/games on Ubuntu/Debian
ENV PATH="/usr/games:${PATH}"

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        cowsay \
        fortune-mod \
        netcat-openbsd && \
    rm -rf /var/lib/apt/lists/*

# Run as a non-root user; /app stays writable so wisecow.sh can create its FIFO pipe
RUN useradd --create-home --shell /bin/bash wisecow
WORKDIR /app

COPY wisecow.sh .
RUN sed -i 's/\r$//' wisecow.sh && \
    chmod +x wisecow.sh && \
    chown -R wisecow:wisecow /app

USER wisecow

EXPOSE 4499

CMD ["./wisecow.sh"]
