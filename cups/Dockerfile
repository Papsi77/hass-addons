FROM ghcr.io/hassio-addons/debian-base:9.3.0

ARG CUPS_VERSION=2.4.10-3+deb13u2

LABEL io.hass.version="1.0" io.hass.type="addon" io.hass.arch="aarch64|amd64"

# Set shell
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

RUN apt update \
    && apt install -y --no-install-recommends \
        cups=${CUPS_VERSION} \
        libcupsimage2t64 \
        sudo \
        locales \
        avahi-daemon \
        libnss-mdns \
        dbus \
        colord \
        printer-driver-all-enforce \
        openprinting-ppds \
        hpijs-ppds \
        hp-ppd \
        hplip \
        gnupg2 \
        lsb-release \
        nano \
        samba \
        smbclient \
        bash-completion \
        procps \
        whois \
        curl \
        bc \
    && apt-get clean -y \
    && rm -rf /var/lib/apt/lists/*

COPY SWIFTINT_PL70e-BT_Linux_driver_file-amd64_v1.0.deb /tmp/pl70e-driver.deb

RUN dpkg -i /tmp/pl70e-driver.deb \
    && ldconfig \
    && rm -f /tmp/pl70e-driver.deb \
    && test -x /usr/lib/cups/filter/ShippingPrinter/Filter/rastertolabel \
    && test -f /usr/share/cups/model/ShippingPrinter/PL70e-BT.ppd

COPY rootfs /

# Add user and disable sudo password checking
RUN useradd \
    --groups=sudo,lp,lpadmin \
    --create-home \
    --home-dir=/home/print \
    --shell=/bin/bash \
    --password=$(mkpasswd print) \
    print \
    && sed -i '/%sudo[[:space:]]/ s/ALL[[:space:]]*$/NOPASSWD:ALL/' /etc/sudoers

EXPOSE 631

RUN chmod a+x /run.sh

CMD ["/run.sh"]
