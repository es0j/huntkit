# ------------------------------
# Stage 1: Go tools
# ------------------------------
FROM ubuntu AS builder

ENV GOPATH=/go
ENV PATH=${GOPATH}/bin:/usr/local/go/bin:${PATH}
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
  apt-get install -y --no-install-recommends \
  git \
  libpcap-dev \
  gcc \
  libc6-dev \
  ca-certificates && \
  rm -rf /var/lib/apt/lists/*

# Recent Go toolchain (built against the same glibc as the final image)
COPY --from=golang:1.26 /usr/local/go /usr/local/go

# -trimpath -s -w: strip symbols/DWARF -> ~30% smaller binaries
RUN for pkg in \
    github.com/hahwul/dalfox/v2@latest \
    github.com/ffuf/ffuf@latest \
    github.com/lc/gau/v2/cmd/gau@latest \
    github.com/projectdiscovery/httpx/cmd/httpx@latest \
    github.com/projectdiscovery/nuclei/v2/cmd/nuclei@latest \
    github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest \
    github.com/tomnomnom/unfurl@latest \
    github.com/OJ/gobuster/v3@latest \
    github.com/projectdiscovery/naabu/v2/cmd/naabu@latest \
  ; do go install -trimpath -ldflags="-s -w" "$pkg" || exit 1; done

# aquatone has replace directives in go.mod, so `go install @latest` is refused
RUN git clone --depth 1 https://github.com/shelld3v/aquatone /tmp/aquatone && \
  cd /tmp/aquatone && \
  go build -trimpath -ldflags="-s -w" -o /go/bin/aquatone . && \
  rm -rf /tmp/aquatone


# ------------------------------
# Stage 2: Final image
# ------------------------------
FROM ubuntu

LABEL maintainer="es0j"

ENV HOME=/root
ENV TOOLS="/opt"
ENV ADDONS="/usr/share/addons"
ENV WORDLISTS="/usr/share/wordlists"
# /usr/bin first: the Go httpx must win over the Python httpx CLI pulled in by dirsearch
ENV PATH=/usr/bin:${PATH}
ENV DEBIAN_FRONTEND=noninteractive
ENV PIP_NO_CACHE_DIR=1
ENV PIP_BREAK_SYSTEM_PACKAGES=1
ENV PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /root
RUN mkdir -p $WORDLISTS $ADDONS

# System packages + wpscan (build deps are removed in the same layer)
RUN apt-get update && \
  apt-get install -y --no-install-recommends \
  ca-certificates \
  dnsutils \
  git \
  jq \
  net-tools \
  python3 \
  python3-pip \
  wget \
  whois \
  dirb \
  nmap \
  hydra \
  sqlmap \
  libpcap0.8t64 \
  ruby \
  libcurl4t64 \
  libxslt1.1 \
  zlib1g && \
  BUILD_DEPS="gcc make ruby-dev libcurl4-openssl-dev libxml2-dev libxslt1-dev zlib1g-dev" && \
  apt-get install -y --no-install-recommends $BUILD_DEPS && \
  gem install --no-document wpscan && \
  apt-get purge -y --auto-remove $BUILD_DEPS && \
  rm -rf /var/lib/gems/*/cache /root/.gem /root/.local/share/gem && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/* /usr/share/doc/* /usr/share/man/* /usr/share/info/*

# ------------------------------
# --- Wordlists ---
# ------------------------------

RUN git clone --depth 1 https://github.com/danielmiessler/SecLists.git $WORDLISTS/seclists && \
  rm -rf $WORDLISTS/seclists/.git

# ------------------------------
# --- Tools ---
# ------------------------------

COPY --from=builder /go/bin/ /usr/bin/

# Headless Chromium for aquatone (Chrome for Testing "chrome-headless-shell", amd64).
# Wrapper adds --no-sandbox since the container runs as root; chromedp finds it as `chromium`.
RUN apt-get update && \
  apt-get install -y --no-install-recommends \
  libnss3 libnspr4 libatk1.0-0 libatk-bridge2.0-0 libcups2 libdrm2 libdbus-1-3 \
  libxkbcommon0 libxcomposite1 libxdamage1 libxfixes3 libxrandr2 libasound2t64 \
  libpango-1.0-0 libcairo2 libexpat1 fonts-liberation && \
  # libgbm.so.1 must exist for the loader, but its Mesa/LLVM deps (~180 MB) are only
  # used with a GPU; aquatone runs with --disable-gpu, so ship just the library.
  cd /tmp && apt-get download libgbm1 && dpkg -x libgbm1_*.deb /tmp/gbm && \
  cp -a /tmp/gbm/usr/lib/*-linux-gnu/libgbm.so.1* /usr/local/lib/ && ldconfig && \
  rm -rf /tmp/gbm /tmp/libgbm1_*.deb && cd / && \
  URL=$(wget -qO- https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json | \
    jq -r '.channels.Stable.downloads["chrome-headless-shell"][] | select(.platform=="linux64") | .url') && \
  wget -q -O /tmp/chs.zip "$URL" && \
  python3 -m zipfile -e /tmp/chs.zip /opt/ && \
  mv /opt/chrome-headless-shell-linux64 /opt/chromium && \
  chmod -R a+rX /opt/chromium && chmod a+x /opt/chromium/chrome-headless-shell && \
  rm /tmp/chs.zip && \
  if ldd /opt/chromium/chrome-headless-shell | grep 'not found'; then exit 1; fi && \
  printf '#!/bin/sh\nexec /opt/chromium/chrome-headless-shell --no-sandbox "$@"\n' > /usr/local/bin/chromium && \
  chmod +x /usr/local/bin/chromium && \
  ln -s /usr/local/bin/chromium /usr/local/bin/chromium-browser && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/* /usr/share/doc/* /usr/share/man/*

# wafw00f, whatweb, eyeballer, dirsearch
RUN python3 -m pip install wafw00f && \
  git clone --depth 1 https://github.com/urbanadventurer/WhatWeb.git $TOOLS/whatweb && \
  chmod a+x $TOOLS/whatweb/whatweb && \
  ln -sf $TOOLS/whatweb/whatweb /usr/local/bin/whatweb && \
  rm -rf $TOOLS/whatweb/.git && \
  \
  git clone --depth 1 https://github.com/BishopFox/eyeballer $TOOLS/eyeballer && \
  cd $TOOLS/eyeballer && \
  # GPU is never available here: on amd64 the CPU-only wheel is ~1 GB smaller
  if [ "$(uname -m)" = "x86_64" ]; then sed -i 's/^tensorflow$/tensorflow-cpu/' requirements.txt; fi && \
  python3 -m pip install -r requirements.txt && \
  chmod a+x eyeballer.py && \
  ln -sf $TOOLS/eyeballer/eyeballer.py /usr/local/bin/eyeballer && \
  wget -q https://github.com/BishopFox/eyeballer/releases/download/3.0/bishop-fox-pretrained-v3.h5 && \
  rm -rf $TOOLS/eyeballer/.git && \
  \
  git clone --depth 1 https://github.com/maurosoria/dirsearch.git $TOOLS/dirsearch && \
  cd $TOOLS/dirsearch && \
  python3 -m pip install -r requirements.txt && \
  chmod a+x dirsearch.py && \
  ln -sf $TOOLS/dirsearch/dirsearch.py /usr/local/bin/dirsearch && \
  rm -rf $TOOLS/dirsearch/.git && \
  \
  # C++ headers only used to compile custom TF ops (~300 MB)
  rm -rf /usr/local/lib/python3*/dist-packages/tensorflow/include && \
  find /usr/local/lib/python3* -depth -name __pycache__ -type d -exec rm -rf {} + && \
  rm -rf /root/.cache

# Symlink other wordlists / addons
RUN ln -sf /usr/share/dirb/wordlists $WORDLISTS/dirb && \
  ln -sf /usr/share/nmap/nselib/data/passwords.lst $WORDLISTS/nmap.lst && \
  ln -s /usr/share/nmap/scripts/ $ADDONS/nmap

COPY ./startup.sh /startup.sh

ENTRYPOINT ["bash", "/startup.sh"]
CMD ["/bin/bash"]
