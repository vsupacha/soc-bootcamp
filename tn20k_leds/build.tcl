# Gowin EDA batch build: gw_sh build.tcl  (run from tn20k_leds)
set_device -name GW2AR-18C GW2AR-LV18QN88C8/I7
add_file top.v
add_file top.cst
set_option -top_module top
set_option -output_base_name tn20k_leds
set_option -verilog_std v2001
run all
