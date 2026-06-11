# Build the Frame FPGA bitstream with Lattice Radiant inside an x86-64 Linux
# container. Radiant is Linux/Windows-only, so on Apple Silicon this image runs
# emulated (linux/amd64). Radiant itself is NOT baked in (it's large and
# auth-walled); it is installed once into a named volume by install-radiant.sh.
FROM --platform=linux/amd64 debian:bullseye

# Build tools used by source/fpga/Makefile's `radiant` + `package` targets,
# plus the X/font/runtime libraries Lattice Radiant needs to launch.
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates make lz4 xxd git procps file coreutils \
        libgomp1 libusb-0.1-4 libusb-1.0-0 libncurses5 \
        lsb-release locales xvfb xauth \
        # X11 / Qt runtime libs that the Radiant installer + tools link against
        # (the InstallBuilder binary needs these even in --mode unattended)
        libx11-6 libx11-xcb1 libxcb1 libxext6 libxrender1 libxtst6 libxi6 \
        libxft2 libxrandr2 libxfixes3 libxcursor1 libxdamage1 libxcomposite1 \
        libxss1 libxinerama1 libxkbcommon0 libxkbcommon-x11-0 libxmu6 \
        # Qt 'xcb' platform plugin runtime deps (needed by Radiant's Export tools)
        libxcb-xinerama0 libxcb-icccm4 libxcb-image0 libxcb-keysyms1 \
        libxcb-randr0 libxcb-render-util0 libxcb-render0 libxcb-shape0 \
        libxcb-sync1 libxcb-xfixes0 libxcb-xkb1 libxcb-util1 libxcb-shm0 \
        libxcb-glx0 libxcb-dri2-0 libxcb-dri3-0 libxcb-present0 libxcb-xinput0 \
        libsm6 libice6 libfreetype6 fontconfig libfontconfig1 \
        libglib2.0-0 libgl1 libglu1-mesa libdbus-1-3 \
        libopengl0 libglx0 libglvnd0 libegl1 libgles2 libglapi-mesa \
    && sed -i 's/# en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen && locale-gen \
    && rm -rf /var/lib/apt/lists/*

ENV LANG=en_US.UTF-8
# Radiant version is auto-detected at run time (install-radiant.sh / build.sh
# glob /opt/lscc/radiant/*/bin/lin64), so any version works (2023.2, 2025.2, ...).

COPY install-radiant.sh build.sh install.qs /usr/local/bin/
RUN chmod +x /usr/local/bin/install-radiant.sh /usr/local/bin/build.sh

WORKDIR /repo/source/fpga
CMD ["/bin/bash"]
