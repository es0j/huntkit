FROM ubuntu AS builder

# Environment Variables
ENV GO111MODULE=on
ENV GOROOT=/usr/local/go
ENV GOPATH=/go
ENV PATH=${GOPATH}/bin:${GOROOT}/bin:${PATH}
ENV DEBIAN_FRONTEND=noninteractive

# Install Essentials
RUN apt update && \
  apt install -y --no-install-recommends --fix-missing \
  wget \
  tar \
  libpcap-dev \
  gcc \
  make \
  ca-certificates && \
  update-ca-certificates && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/*

# Install go
RUN cd /opt && \
  ARCH=$( arch | sed s/aarch64/arm64/ | sed s/x86_64/amd64/ ) && \
  wget https://dl.google.com/go/go1.21.1.linux-${ARCH}.tar.gz && \
  tar -xvf go1.21.1.linux-${ARCH}.tar.gz && \
  rm -rf /opt/go1.21.1.linux-${ARCH}.tar.gz && \
  mv go /usr/local

# dalfox
RUN go install github.com/hahwul/dalfox/v2@latest

# fuff
RUN go install github.com/ffuf/ffuf@latest

# gau
RUN go install github.com/lc/gau/v2/cmd/gau@latest

# httpx
RUN go install -v github.com/projectdiscovery/httpx/cmd/httpx@latest

# nuclei
RUN go install -v github.com/projectdiscovery/nuclei/v2/cmd/nuclei@latest

# subfinder
RUN go install -v github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest

# unfurl
RUN go install -v github.com/tomnomnom/unfurl@latest

#gobuster
RUN go install github.com/OJ/gobuster/v3@latest

#naabu
RUN go install -v github.com/projectdiscovery/naabu/v2/cmd/naabu@latest

#aquatone
RUN GO111MODULE=off go install github.com/shelld3v/aquatone@latest


# Stage 2: Final minimal image
FROM ubuntu

LABEL maintainer="es0j"

# Environment Variables
ENV HOME=/root
ENV TOOLS="/opt"
ENV ADDONS="/usr/share/addons"
ENV WORDLISTS="/usr/share/wordlists"
ENV PATH=/usr/bin:${PATH}
ENV DEBIAN_FRONTEND=noninteractive

# Create working dirs
WORKDIR /root
RUN mkdir $WORDLISTS && mkdir $ADDONS


# ------------------------------
# --- Common Dependencies ---
# ------------------------------

# Install Essentials
RUN apt update && \
  apt install -y --no-install-recommends --fix-missing \
  dnsutils \
  git \
  jq \
  net-tools \
  python3 \
  python3-pip \
  wget \
  whois \
  make \
  gcc \
  && apt-get clean && \
  rm -rf /var/lib/apt/lists/*


  # Install tools & dependencies
RUN apt-get update && \
  apt-get install -y --no-install-recommends --fix-missing \
  dirb \
  nmap \
  hydra \
  sqlmap\
  # wpscan
  libcurl4-openssl-dev \
  libxml2 \
  libxml2-dev \
  libxslt1-dev \
  ruby-dev \
  chromium-browser \
  zlib1g-dev && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/*


RUN gem install wpscan

# ------------------------------
# --- Wordlists ---
# ------------------------------

# seclists
RUN  git clone --depth 1 https://github.com/danielmiessler/SecLists.git $WORDLISTS/seclists && \
  rm -rf $WORDLISTS/seclists/.git

# Install Python common dependencies
#RUN python3 -m pip install --upgrade --break-system-packages paramiko

# ------------------------------
# --- Tools ---
# ------------------------------

#httpx
COPY --from=builder /go/bin/httpx /usr/bin/httpx

COPY --from=builder /go/bin/ffuf /usr/bin/ffuf

COPY --from=builder /go/bin/nuclei /usr/bin/nuclei

COPY --from=builder /go/bin/dalfox /usr/bin/dalfox

COPY --from=builder /go/bin/gau /usr/bin/gau

COPY --from=builder /go/bin/subfinder /usr/bin/subfinder

COPY --from=builder /go/bin/unfurl /usr/bin/unfurl

COPY --from=builder /go/bin/gobuster /usr/bin/gobuster

COPY --from=builder /go/bin/naabu /usr/bin/naabu

COPY --from=builder /go/bin/aquatone /usr/bin/aquatone
# wafw00f
RUN python3 -m pip install --break-system-packages wafw00f

# wfuzz
# RUN pip install wfuzz

# whatweb
RUN git clone --depth 1 https://github.com/urbanadventurer/WhatWeb.git $TOOLS/whatweb && \
  cd $TOOLS/whatweb && \
  chmod a+x whatweb && \
  ln -sf $TOOLS/whatweb/whatweb /usr/local/bin/whatweb && \
  rm -rf $TOOLS/.git

# eyeballer
RUN git clone --depth 1 https://github.com/BishopFox/eyeballer $TOOLS/eyeballer && \
  cd $TOOLS/eyeballer && \
  python3 -m pip install --break-system-packages -r requirements.txt  && \
  chmod a+x eyeballer.py && \
  ln -sf $TOOLS/eyeballer/eyeballer.py /usr/local/bin/eyeballer && \
  wget https://github.com/BishopFox/eyeballer/releases/download/3.0/bishop-fox-pretrained-v3.h5 && \
  rm -rf $TOOLS/.git

# dirsearch
RUN git clone --depth 1 https://github.com/maurosoria/dirsearch.git $TOOLS/dirsearch && \
  cd $TOOLS/dirsearch && \
  python3 -m pip install --break-system-packages -r requirements.txt  && \
  chmod a+x dirsearch.py && \
  ln -sf $TOOLS/dirsearch/dirsearch.py /usr/local/bin/dirsearch  && \
  rm -rf $TOOLS/.git


#COPY SecLists/Discovery $WORDLISTS/seclists/

# Symlink other wordlists
RUN ln -sf $( find /go/pkg/mod/github.com/\!o\!w\!a\!s\!p/\!amass -name wordlists ) $WORDLISTS/amass && \
  #ln -sf /usr/share/brutespray/wordlist $WORDLISTS/brutespray && \
  ln -sf /usr/share/dirb/wordlists $WORDLISTS/dirb && \
  #ln -sf /usr/share/setoolkit/src/fasttrack/wordlist.txt $WORDLISTS/fasttrack.txt && \
  #ln -sf /opt/metasploit-framework/embedded/framework/data/wordlists $WORDLISTS/metasploit && \
  ln -sf /usr/share/nmap/nselib/data/passwords.lst $WORDLISTS/nmap.lst 
  #ln -sf /etc/theHarvester/wordlists $WORDLISTS/theharvester

# ------------------------------
# --- Other utilities ---
# ------------------------------

# Copy the startup script across
COPY ./startup.sh /startup.sh

# ------------------------------
# --- Config ---
# ------------------------------

# Easier to access list of nmap scripts
RUN ln -s /usr/share/nmap/scripts/ $ADDONS/nmap

# ------------------------------
# --- Finished ---
# ------------------------------

# Start up commands
ENTRYPOINT ["bash", "/startup.sh"]
CMD ["/bin/bash"]
