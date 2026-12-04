DIR ?= quant
N   ?= 2
sim:
	iverilog -g2005 -s tb_lenet -o tb.vvp rtl/*.v tb/tb_lenet.v
	vvp -n tb.vvp +DIR=$(DIR) +N=$(N)
sim_axi:
	iverilog -g2005 -s tb_lenet_axi -o tb_axi.vvp rtl/*.v tb/tb_lenet_axi.v
	vvp -n tb_axi.vvp +DIR=$(DIR) +N=$(N)
