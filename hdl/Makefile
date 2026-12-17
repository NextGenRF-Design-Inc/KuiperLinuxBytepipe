wrkDir:=${PWD}
srcDir:=$(dir $(lastword $(MAKEFILE_LIST)))
hdlDir:=$(wrkDir)/Adi/hdl
whichVivado:= $(shell which vivado) |rev | cut -d'/' -f3- |rev
vivadoDir=$(shell echo $(whichVivado))
# Lazily evaluated with ?=, so a DEV passed on the command line or in the
# environment skips the prompt entirely. With the previous `:=` the shell ran
# at parse time even when DEV was overridden, so every non-interactive
# invocation -- CI, nohup, `make variants` -- blocked on a `read` nobody could
# answer, or silently took an empty answer when stdin was not a tty.
DEV ?= $(shell bash -c 'read -p "Select Device [ xczu3cg, xczu3eg, xczu2cg, xczu2eg ]: " dev; echo $$dev-sbva484-1-e')
mode ?= lvds
XSA_NAME ?= system_top.xsa

# Which design to build. See hdl/VARIANTS.md.
#   basic     the design as shipped -- no PL hop logic
#   dpd       same PL as basic; DPD comes from the kernel and the device tree
#   dpd-plfh  dpd plus the PL hop-edge generator (the only differing bitstream)
VARIANT ?= basic
VALID_VARIANTS := basic dpd dpd-plfh

.PHONY:	all basic dpd dpd-plfh variants check-variant

all: directories adi_hdl ip build

# Named targets, so `make dpd-plfh` works as well as `make VARIANT=dpd-plfh`.
basic dpd dpd-plfh:
	$(MAKE) -f $(lastword $(MAKEFILE_LIST)) all VARIANT=$@

variants:
	@echo 'Build one variant per directory -- the XSA is system_top.xsa in every'
	@echo 'case, because the BOOT.BIN script hard-codes that name.'
	@echo
	@echo '  basic     the design as shipped; no PL hop logic'
	@echo '  dpd       SAME bitstream as basic. DPD is enabled by the kernel'
	@echo '            (Image_dpd) and the device tree (adi,dac-full-scale-boost),'
	@echo '            not by the PL -- axi_adrv9001 has no DPD parameter.'
	@echo '  dpd-plfh  dpd plus bytepipe_hop_gen on the hop pin. The only'
	@echo '            variant whose bitstream differs. Inert until armed.'
	@echo
	@echo 'Each build writes VARIANT.txt beside the XSA saying what it is and'
	@echo 'which kernel and device tree it must be paired with.'

check-variant:
	@echo '$(VALID_VARIANTS)' | tr ' ' '\n' | grep -qx '$(VARIANT)' || \
	  { echo "ERROR: VARIANT='$(VARIANT)' not one of: $(VALID_VARIANTS)"; exit 1; }

directories:
	@echo 'Source Directory: $(srcDir)'
	@echo 'Build Directory: $(wrkDir)'
	@echo 'Vivado Directory: ' $(vivadoDir)

boards:
	cp -r $(srcDir)/../boards/bytepipe_3cg_som $(vivadoDir)/data/boards/board_files/

ip:
	$(MAKE) -C $(wrkDir)/Adi/hdl/library/util_pack/util_upack2 xilinx || exit $$?;
	$(MAKE) -C $(wrkDir)/Adi/hdl/library/util_pack/util_cpack2 xilinx || exit $$?;
	$(MAKE) -C $(wrkDir)/Adi/hdl/library/sysid_rom xilinx || exit $$?;
	$(MAKE) -C $(wrkDir)/Adi/hdl/library/axi_sysid xilinx || exit $$?;
	$(MAKE) -C $(wrkDir)/Adi/hdl/library/axi_dmac xilinx || exit $$?;
	$(MAKE) -C $(wrkDir)/Adi/hdl/library/axi_adrv9001 xilinx || exit $$?;

build: check-variant
	vivado -mode batch -nojournal -source $(srcDir)/make.tcl -tclargs $(mode) $(DEV) $(XSA_NAME) $(VARIANT)
adi_hdl: | $(hdlDir)

$(hdlDir):
	@mkdir -p $(hdlDir)
	git clone --branch hdl_2023_r2 https://github.com/analogdevicesinc/hdl.git $(hdlDir)
	bash -c 'cd $(hdlDir); git am ../../$(srcDir)/0001-Bytepipe-LVDS-inversion-and-CMOS-swap-support.patch'





