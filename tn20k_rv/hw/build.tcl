# Gowin EDA batch build: gw_sh build.tcl  (run from tn20k_rv/hw; fw_b0..3.hex must exist here)
set_device -name GW2AR-18C GW2AR-LV18QN88C8/I7
add_file soc_top.v
add_file vendor/picorv32.v
add_file soc_top.cst
add_file soc_top.sdc
set_option -top_module soc_top
set_option -output_base_name tn20k_rv
set_option -verilog_std v2001
run all
