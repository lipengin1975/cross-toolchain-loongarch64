# LoongArch cross toolchain, following
# https://loongsonlab.github.io/loongarch-learning/toolchain/compiler.html
# Run: make -j1 all       (individual targets: linux_header binutils gmp mpfr mpc
#                          gcc-simp glibc gcc gdb)

SHELL           := /bin/bash

SYSDIR          := $(shell pwd)
CROSS_HOST      := x86_64-cross-linux-gnu
CROSS_TARGET    := loongarch64-linux-gnu
MABI            := lp64d
BUILD64         := -mabi=lp64d
CROSS_BUILD_DIR := cross-tools-all-202612
PREFIX          := $(SYSDIR)/$(CROSS_BUILD_DIR)
SYSROOT         := $(PREFIX)/sysroot
JOBS            := -j$(shell nproc)

# The just-built cross tools and the locally built GMP/MPFR/MPC must be found
# by later configure scripts and make invocations.
export PATH := $(PREFIX)/bin:$(PATH)
LD_LIBRARY_PATH := $(PREFIX)/lib$(if $(LD_LIBRARY_PATH),:$(LD_LIBRARY_PATH))
export LD_LIBRARY_PATH

LINUX_DIR := src/linux-6.7
BINUTILS  := src/binutils-2.45
GMP       := src/gmp-6.3.0
MPFR      := src/mpfr-4.2.2
MPC       := src/mpc-1.3.1
GCC       := src/gcc-15.2.0
GLIBC     := src/glibc-2.42
GDB       := src/gdb-16.3

.PHONY: all fetch linux_header binutils gmp mpfr mpc gcc-simp glibc gcc gdb

all: linux_header binutils gmp mpfr mpc gcc-simp glibc gcc gdb

# Re-fetch the exact source releases referenced by the guide.
fetch:
	mkdir -p src
	cd src && curl -fL --retry 5 -O https://mirrors.edge.kernel.org/pub/linux/kernel/v6.x/linux-6.7.tar.xz
	cd src && curl -fL --retry 5 -O https://ftp.gnu.org/gnu/binutils/binutils-2.45.tar.xz
	cd src && curl -fL --retry 5 -O https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz
	cd src && curl -fL --retry 5 -O https://ftp.gnu.org/gnu/mpfr/mpfr-4.2.2.tar.xz
	cd src && curl -fL --retry 5 -O https://ftp.gnu.org/gnu/mpc/mpc-1.3.1.tar.gz
	cd src && curl -fL --retry 5 -O https://ftp.gnu.org/gnu/gcc/gcc-15.2.0/gcc-15.2.0.tar.xz
	cd src && curl -fL --retry 5 -O https://ftp.gnu.org/gnu/glibc/glibc-2.42.tar.xz
	cd src && curl -fL --retry 5 -O https://ftp.gnu.org/gnu/gdb/gdb-16.3.tar.xz
	cd src && for f in *.tar.*; do tar -xmf "$$f"; done

# 1. Linux kernel headers ----------------------------------------------------
linux_header:
	cd $(LINUX_DIR) && make mrproper
	cd $(LINUX_DIR) && make ARCH=loongarch INSTALL_HDR_PATH=dest headers_install
	cd $(LINUX_DIR) && find dest/include -name '.*' -delete
	mkdir -pv $(SYSROOT)/usr/include
	cp -rv $(LINUX_DIR)/dest/include/* $(SYSROOT)/usr/include/

# 2. Binutils ----------------------------------------------------------------
binutils:
	cd $(BINUTILS) && rm -rf gdb* libdecnumber readline sim
	cd $(BINUTILS) && rm -rf tools-build && mkdir tools-build
	cd $(BINUTILS)/tools-build && CC=gcc AR=ar AS=as \
	../configure --prefix=$(PREFIX) --build=$(CROSS_HOST) --host=$(CROSS_HOST) \
	             --target=$(CROSS_TARGET) --with-sysroot=$(SYSROOT) --disable-nls \
	             --disable-static --enable-64-bit-bfd
	cd $(BINUTILS)/tools-build && make configure-host $(JOBS)
	cd $(BINUTILS)/tools-build && make $(JOBS)
	cd $(BINUTILS)/tools-build && make install-strip
	cp -v $(BINUTILS)/include/libiberty.h $(SYSROOT)/usr/include/

# 3. GMP --------------------------------------------------------------------
gmp:
	cd $(GMP) && rm -rf build && mkdir -p build
	cd $(GMP)/build && ../configure --prefix=$(PREFIX) --enable-cxx --disable-static
	cd $(GMP)/build && make $(JOBS)
	cd $(GMP)/build && make install

# 4. MPFR -------------------------------------------------------------------
mpfr:
	cd $(MPFR) && rm -rf build && mkdir -p build
	cd $(MPFR)/build && ../configure --prefix=$(PREFIX) --disable-static --with-gmp=$(PREFIX)
	cd $(MPFR)/build && make $(JOBS)
	cd $(MPFR)/build && make install

# 5. MPC --------------------------------------------------------------------
mpc:
	cd $(MPC) && rm -rf build && mkdir -p build
	cd $(MPC)/build && ../configure --prefix=$(PREFIX) --disable-static --with-gmp=$(PREFIX)
	cd $(MPC)/build && make $(JOBS)
	cd $(MPC)/build && make install

# 6. Minimal GCC (no target libc yet) ---------------------------------------
gcc-simp:
	cd $(GCC) && rm -rf tools-build && mkdir tools-build
	cd $(GCC)/tools-build && AR=ar LDFLAGS="-Wl,-rpath,$(PREFIX)/lib" \
	../configure --prefix=$(PREFIX) --build=$(CROSS_HOST) --host=$(CROSS_HOST) \
	  --target=$(CROSS_TARGET) --disable-nls \
	  --with-mpfr=$(PREFIX) --with-gmp=$(PREFIX) \
	  --with-mpc=$(PREFIX) \
	  --with-sysroot=$(SYSROOT) \
	  --disable-decimal-float --disable-libgomp --disable-libitm \
	  --disable-libsanitizer --disable-libquadmath --enable-threads=posix \
	  --disable-target-zlib --with-system-zlib --enable-checking=release \
	  --enable-tls --enable-initfini-array --enable-__cxa_atexit \
	  --with-simd=none \
	  --enable-default-pie \
	  --enable-languages=c,c++,fortran,objc,obj-c++,lto
	cd $(GCC)/tools-build && make all-gcc all-target-libgcc $(JOBS)
	cd $(GCC)/tools-build && make install-strip-gcc install-strip-target-libgcc

# 7. glibc ------------------------------------------------------------------
glibc:
	cd $(GLIBC) && sed -i "s@5.15.0@4.15.0@g" sysdeps/unix/sysv/linux/loongarch/configure{,.ac}
	cd $(GLIBC) && rm -rf build-64 && mkdir -v build-64
	cd $(GLIBC)/build-64 && BUILD_CC="gcc" CC="$(CROSS_TARGET)-gcc $(BUILD64) -mstrict-align" \
	     CXX="$(CROSS_TARGET)-gcc $(BUILD64) -mstrict-align" \
	     AR="$(CROSS_TARGET)-ar" RANLIB="$(CROSS_TARGET)-ranlib" \
	     ../configure --prefix=/usr --host=$(CROSS_TARGET) --build=$(CROSS_HOST) \
	                 --libdir=/usr/lib64 --libexecdir=/usr/lib64/glibc \
	                 --with-binutils=$(PREFIX)/bin \
	                 --with-headers=$(SYSROOT)/usr/include \
	                 --enable-stack-protector=strong \
	                 --enable-add-ons \
	                 --enable-crypt \
	                 --disable-werror libc_cv_slibdir=/usr/lib64 \
	                 --enable-kernel=4.15
	cd $(GLIBC)/build-64 && make $(JOBS)
	mkdir -pv $(SYSROOT)/etc
	cd $(GLIBC)/build-64 && make DESTDIR=$(SYSROOT) install
	cd $(GLIBC)/build-64 && cp -v ../nscd/nscd.conf $(SYSROOT)/etc/nscd.conf
	cd $(GLIBC)/build-64 && mkdir -pv $(SYSROOT)/var/cache/nscd
	cd $(GLIBC)/build-64 && install -v -Dm644 ../nscd/nscd.tmpfiles \
	                 $(SYSROOT)/usr/lib/tmpfiles.d/nscd.conf
	cd $(GLIBC)/build-64 && install -v -Dm644 ../nscd/nscd.service \
	                    $(SYSROOT)/usr/lib/systemd/system/nscd.service

# 8. Full GCC (replaces the minimal one) ------------------------------------
gcc:
	cd $(GCC) && rm -rf tools-build-all && mkdir tools-build-all
	cd $(GCC)/tools-build-all && AR=ar LDFLAGS="-Wl,-rpath,$(PREFIX)/lib" \
	   ../configure --prefix=$(PREFIX) --build=$(CROSS_HOST) \
	                --host=$(CROSS_HOST) --target=$(CROSS_TARGET) \
	                --with-sysroot=$(SYSROOT) --with-mpfr=$(PREFIX) \
	                --with-gmp=$(PREFIX) --with-mpc=$(PREFIX) \
	                --enable-__cxa_atexit --enable-threads=posix --with-system-zlib \
	                --enable-libstdcxx-time --enable-checking=release \
	                --disable-libssp \
	                --with-simd=none \
	                --enable-default-pie \
	                --enable-languages=c,c++,fortran,objc,obj-c++,lto
	cd $(GCC)/tools-build-all && make $(JOBS)
	cd $(GCC)/tools-build-all && make install-strip

# GDB -----------------------------------------------------------------------
# NOTE: the guide's "make DESTDIR=$(PREFIX) install" would double an absolute
# --prefix; install directly into PREFIX instead.
gdb:
	rm -rf $(GDB)/build
	mkdir -p $(GDB)/build
	cd $(GDB)/build && ../configure --prefix=$(PREFIX) \
	                   --build=$(CROSS_HOST) \
	                   --host=$(CROSS_HOST) --target=$(CROSS_TARGET) \
	                   --with-sysroot=$(SYSROOT) --enable-64-bit-bfd \
	                   --with-gmp=$(PREFIX) --with-mpfr=$(PREFIX)
	cd $(GDB)/build && make $(JOBS)
	cd $(GDB)/build && make install-strip
