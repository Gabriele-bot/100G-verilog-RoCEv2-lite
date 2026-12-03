TB_TOP = tb_RoCE_qp_state_module
SIMULATOR ?= QUESTA
GUI ?= 0
WAVE_N ?= 6

$(info Using simulator: $(SIMULATOR) (GUI=$(GUI)))

ifeq ($(SIMULATOR), VIVADO)
VLOG = xvlog
VSIM = xsim
VOPTARGS =
ifeq ($(GUI), 1)
VSIMCMDS = -gui -tclbatch run.tcl
else
VSIMCMDS = -runall
endif
VLOG_SV_OPT = -sv
else ifeq ($(SIMULATOR), QUESTA)
VLOG = vlog
VSIM = vsim
VOPTARGS = -voptargs=+acc
ifeq ($(GUI), 1)
VSIMCMDS = -onfinish stop -do "do wave.do $(WAVE_N); run -all"
else
VSIMCMDS = -c -do "run -all; quit -f"
endif
VLOG_SV_OPT = -sv
endif

SRC = ../../header_files/RoCE_parameters.sv \
      ../qpn_fifo_init.sv \
      ../RoCE_qp_state_module.sv \
      tb_RoCE_qp_state_module.sv

rtl:
ifeq ($(SIMULATOR), VIVADO)
	$(VLOG) $(VLOG_SV_OPT) $(SRC)
	xelab work.$(TB_TOP) -debug typical -s $(TB_TOP)_snap
else
	$(VLOG) -work work $(VLOG_SV_OPT) $(SRC)
endif

sim: rtl
ifeq ($(SIMULATOR), VIVADO)
	$(VSIM) $(TB_TOP)_snap $(VSIMCMDS)
else
	$(VSIM) $(VOPTARGS) work.$(TB_TOP) $(VSIMCMDS)
endif

clean:
	rm -rf *.wdb *.jou *.log *.pb .Xil work xsim.dir transcript modelsim.ini vsim.wlf
