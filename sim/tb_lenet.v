// Testbench bit-exact terhadap golden model. Plusargs: +DIR=<folder quant> +N=<jumlah citra>
`timescale 1ns/1ps
module tb_lenet;
    localparam MAXN = 50;
    reg clk = 0; always #5 clk = ~clk;
    reg rst = 1, ld_we = 0, start = 0;
    reg [1:0] ld_sel; reg [16:0] ld_addr; reg [31:0] ld_data;
    wire busy, done; wire [1:0] pred; wire [99:0] logits;

    lenet_core dut (.clk(clk), .rst(rst), .ld_we(ld_we), .ld_sel(ld_sel), .ld_addr(ld_addr),
        .ld_data(ld_data), .start(start), .busy(busy), .done(done), .pred(pred), .logits(logits));

    reg [127:0] wm  [0:4969];
    reg [63:0]  pm  [0:287];
    reg [7:0]   vin [0:MAXN*3072-1];
    reg [7:0]   v1  [0:MAXN*5880-1];
    reg [7:0]   v3  [0:MAXN*468-1];
    reg [7:0]   v5  [0:MAXN*120-1];
    reg [7:0]   v6  [0:MAXN*86-1];
    reg [31:0]  v7  [0:MAXN*4-1];
    reg [7:0]   vp  [0:MAXN-1];

    integer n, N, i, j, errors = 0, cycles, e;
    integer cnt [0:3];
    reg [1023:0] dir;

    task load(input [1:0] sel, input integer addr, input [31:0] data);
        begin @(negedge clk); ld_we = 1; ld_sel = sel; ld_addr = addr; ld_data = data; end
    endtask

    // bandingkan setiap penulisan feature map dengan golden
    always @(posedge clk) if (dut.pw_we) begin
        case (dut.layer)
            0: e = v1[n*5880 + dut.pw_addr];
            1: e = v3[n*468  + dut.pw_addr];
            2: e = v5[n*120  + dut.pw_addr];
            3: e = v6[n*86   + dut.pw_addr];
            default: e = -1;
        endcase
        cnt[dut.layer] = cnt[dut.layer] + 1;
        if (dut.pw_data !== e[7:0]) begin
            errors = errors + 1;
            if (errors <= 10) $display("BEDA citra %0d layer %0d addr %0d: rtl %0d golden %0d",
                                       n, dut.layer, dut.pw_addr, dut.pw_data, e);
        end
    end

    initial begin
        if (!$value$plusargs("DIR=%s", dir)) dir = "quant";
        if (!$value$plusargs("N=%d", N)) N = 2;
        $readmemh({dir, "/w.hex"}, wm);
        $readmemh({dir, "/p.hex"}, pm);
        $readmemh({dir, "/vec_input.hex"}, vin);
        $readmemh({dir, "/vec_L1_pool.hex"}, v1);
        $readmemh({dir, "/vec_L3_pool.hex"}, v3);
        $readmemh({dir, "/vec_L5_dense.hex"}, v5);
        $readmemh({dir, "/vec_L6_dense.hex"}, v6);
        $readmemh({dir, "/vec_L7_dense.hex"}, v7);
        $readmemh({dir, "/vec_pred.hex"}, vp);
        repeat (4) @(negedge clk); rst = 0;
        for (i = 0; i < 4970; i = i + 1)
            for (j = 0; j < 16; j = j + 1) load(0, i*16 + j, wm[i][j*8 +: 8]);
        for (i = 0; i < 288; i = i + 1) begin
            load(1, 2*i, pm[i][31:0]); load(1, 2*i + 1, pm[i][63:32]);
        end
        for (n = 0; n < N; n = n + 1) begin
            for (i = 0; i < 3072; i = i + 1) load(2, i, vin[n*3072 + i]);
            @(negedge clk); ld_we = 0; start = 1;
            for (i = 0; i < 4; i = i + 1) cnt[i] = 0;
            @(negedge clk); start = 0; cycles = 1;
            while (!done) begin
                @(negedge clk); cycles = cycles + 1;
                if (cycles > 300000) begin $display("TIMEOUT"); $finish; end
            end
            if (cnt[0] != 5880 || cnt[1] != 468 || cnt[2] != 120 || cnt[3] != 86) begin
                errors = errors + 1;
                $display("Jumlah tulis salah: %0d %0d %0d %0d", cnt[0], cnt[1], cnt[2], cnt[3]);
            end
            for (i = 0; i < 4; i = i + 1)
                if (logits[i*25 +: 25] !== v7[n*4 + i][24:0]) begin
                    errors = errors + 1;
                    $display("BEDA logit citra %0d kelas %0d: rtl %0d golden %0d", n, i,
                             $signed(logits[i*25 +: 25]), $signed(v7[n*4 + i]));
                end
            if (pred !== vp[n][1:0]) begin errors = errors + 1; $display("BEDA pred citra %0d", n); end
            $display("citra %0d: pred %0d (golden %0d), %0d siklus, total error %0d",
                     n, pred, vp[n], cycles, errors);
        end
        if (errors == 0) $display("LULUS: %0d citra bit-exact", N);
        else             $display("GAGAL: %0d error", errors);
        $finish;
    end
endmodule
