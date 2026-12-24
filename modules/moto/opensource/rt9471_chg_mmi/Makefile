# SPDX-License-Identifier: GPL-2.0-only
# Out-of-tree build wrapper, used by the LineageOS inline kernel build
# (TARGET_KERNEL_EXT_MODULES) and by "make -C <kernel> M=<this dir>" builds.
KERNEL_SRC ?= /lib/modules/$(shell uname -r)/build
M ?= $(shell pwd)
EXTRA_SYMS := $(wildcard $(M)/../mmi_charger/Module.symvers $(M)/../mmi_discrete_charger/Module.symvers $(M)/../mmi_tcpc/Module.symvers)
KBUILD_OPTIONS += KBUILD_EXTRA_SYMBOLS="$(EXTRA_SYMS)"

all: modules

modules modules_install clean:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) $@ $(KBUILD_OPTIONS)
