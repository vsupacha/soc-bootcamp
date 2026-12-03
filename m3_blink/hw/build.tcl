# Gowin EDA batch build: gw_sh build.tcl  (run from m3_blink/hw)
# Education edition ships only the C6/I5 speed grade; same die as the board's C7/I6.
set_device -name GW1NSR-4C GW1NSR-LV4CQN48PC6/I5
add_file top.v
add_file top.cst
add_file ip/gowin_empu/gowin_empu_top.v
add_file ip/gowin_empu/gowin_empu.v
set_option -top_module top
set_option -include_path {ip/gowin_empu}
set_option -output_base_name m3_blink
set_option -verilog_std v2001
run all
