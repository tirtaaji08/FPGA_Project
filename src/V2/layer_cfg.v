// Tabel layer (topologi tetap; bobot, bias, M0, shift dimuat dari luar).
// FC diperlakukan sebagai konvolusi 1x1 posisi dengan RL = R.
module layer_cfg #(parameter LANES = 30) (
    input  wire [2:0] layer,
    output reg        pool,
    output reg  [3:0] passes,   // jumlah grup LANES kanal = ceil(cout/LANES)
    output reg  [6:0] cout,
    output reg  [3:0] oh, ow,   // ukuran output SETELAH pooling
    output reg  [8:0] rl,       // KW*IC : byte berurutan per baris kernel
    output reg  [2:0] kh,
    output reg  [8:0] ic,
    output reg  [8:0] ls,       // IW*IC : stride baris input
    output reg  [9:0] xstep,    // S*IC
    output reg  [9:0] ystep,    // S*IW*IC
    output reg  [8:0] r         // KH*KW*IC : bobot per kanal output
);
    localparam P0 = (30  + LANES - 1) / LANES, P1 = (13 + LANES - 1) / LANES,
               P2 = (120 + LANES - 1) / LANES, P3 = (86 + LANES - 1) / LANES,
               P4 = (4   + LANES - 1) / LANES;

    always @* begin
        case (layer)
        3'd0: begin pool=1; passes=P0; cout=30;  oh=14; ow=14; rl=15;  kh=5; ic=3;  ls=96;  xstep=6;  ystep=192; r=75;  end
        3'd1: begin pool=1; passes=P1; cout=13;  oh=6;  ow=6;  rl=90;  kh=3; ic=30; ls=420; xstep=60; ystep=840; r=270; end
        3'd2: begin pool=0; passes=P2; cout=120; oh=1;  ow=1;  rl=468; kh=1; ic=0;  ls=0;   xstep=0;  ystep=0;   r=468; end
        3'd3: begin pool=0; passes=P3; cout=86;  oh=1;  ow=1;  rl=120; kh=1; ic=0;  ls=0;   xstep=0;  ystep=0;   r=120; end
        default: begin pool=0; passes=P4; cout=4; oh=1; ow=1;  rl=86;  kh=1; ic=0;  ls=0;   xstep=0;  ystep=0;   r=86;  end
        endcase
    end
endmodule
