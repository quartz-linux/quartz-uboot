FROM registry.fedoraproject.org/fedora:45
# what u-boot's qcom_defconfig needs to cross-build: the aarch64 gcc, the host
# tools kbuild compiles for itself (gnutls and openssl for mkeficapsule/mkimage,
# swig and python headers for pylibfdt) and lz4 for the packing step
RUN dnf -y install gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu gcc make bison flex bc \
        diffutils findutils git-core openssl openssl-devel gnutls-devel libuuid-devel \
        python3 python3-devel python3-setuptools swig dtc lz4 xxd which && dnf clean all
