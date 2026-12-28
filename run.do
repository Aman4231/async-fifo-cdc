onerror {quit -code 1}
if {![file isdirectory work]} {vlib work}
vlog rtl/*.v tb/*.sv
vsim -onfinish stop work.fifo_tb
run -all
quit -f
