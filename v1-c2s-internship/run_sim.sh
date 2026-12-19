#!/bin/sh
# Runs both testbenches with Icarus Verilog. Needs iverilog and vvp.
set -e
cd "$(dirname "$0")/tb"
iverilog -g2005 -o mod.vvp tb_mod_ops.v ../rtl/mod_add.v ../rtl/mod_sub.v ../rtl/mod_multi.v ../rtl/mod_inv.v
vvp -n mod.vvp
iverilog -g2005 -o top.vvp top_module_tb.v ../rtl/*.v
vvp -n top.vvp      # about one minute
