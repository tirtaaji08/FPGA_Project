// Testbench AXI4-Lite. Plusargs: +DIR=<folder quant> +N=<jumlah citra, 1..50>
`timescale 1ns/1ps
module tb_lenet_axi;
    localparam MAXN = 50;
    localparam [31:0] EXP_CYCLES = 32'd161270;
    // alamat
    localparam [17:0] A_CTRL = 18'h00000, A_STAT = 18'h00004, A_PRED = 18'h00008,
                      A_LOGIT = 18'h00010, A_CYC = 18'h00020, A_ID = 18'h00024,
                      A_PARAM = 18'h01000, A_IMG = 18'h02000, A_WGT = 18'h20000;
    // nilai STATUS
    localparam [31:0] ST_BUSY = 32'h01, ST_DONE = 32'h02, ST_EBUSY = 32'h0C,
                      ST_ERANGE = 32'h14, ST_ESTRB = 32'h24;

    reg clk = 0; always #5 clk = ~clk;
    reg aresetn = 0;
    reg [17:0] awaddr = 0, araddr = 0; reg [31:0] wdata = 0; reg [3:0] wstrb = 0;
    reg awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    wire awready, wready, bvalid, arready, rvalid;
    wire [1:0] bresp, rresp; wire [31:0] rdata;

    lenet_axi dut (.s_axi_aclk(clk), .s_axi_aresetn(aresetn),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready));

    reg [127:0] wm  [0:4969];
    reg [63:0]  pm  [0:287];
    reg [7:0]   vin [0:MAXN*3072-1];
    reg [31:0]  v7  [0:MAXN*4-1];
    reg [7:0]   vp  [0:MAXN-1];

    integer N, n, i, k, errors = 0, checks = 0, err0;
    integer pulses = 0, p0, leaks = 0;
    reg [16:0] last_addr [0:1]; reg [31:0] last_data [0:1];
    reg [31:0] rd;
    reg [1023:0] dir;

    // pantau port load core
    always @(posedge clk) if (dut.ld_we) begin
        pulses = pulses + 1;
        last_addr[0] = last_addr[1]; last_data[0] = last_data[1];
        last_addr[1] = dut.ld_addr;  last_data[1] = dut.ld_data;
        if (dut.core_busy) leaks = leaks + 1;
    end

    initial begin
        #200_000_000;
        $display("GAGAL: watchdog timeout (handshake atau done macet)");
        $finish;
    end

    task check(input [31:0] got, input [31:0] exp, input [319:0] what);
        begin
            checks = checks + 1;
            if (got !== exp) begin
                errors = errors + 1;
                if (errors <= 20) $display("  BEDA %0s: dapat %08h, harap %08h", what, got, exp);
            end
        end
    endtask

    task report(input [511:0] name);
        begin
            if (errors == err0) $display("[OK]    %0s", name);
            else                $display("[GAGAL] %0s (%0d error)", name, errors - err0);
            err0 = errors;
        end
    endtask

    // d_aw, d_w, d_b: tunda (clock) AWVALID, WVALID, BREADY
    task axi_wr_x(input [17:0] a, input [31:0] d, input [3:0] s,
                  input integer d_aw, input integer d_w, input integer d_b);
        begin
            @(negedge clk);
            fork
                begin
                    repeat (d_aw) @(negedge clk);
                    awaddr = a; awvalid = 1;
                    @(posedge clk); while (!awready) @(posedge clk);
                    @(negedge clk); awvalid = 0;
                end
                begin
                    repeat (d_w) @(negedge clk);
                    wdata = d; wstrb = s; wvalid = 1;
                    @(posedge clk); while (!wready) @(posedge clk);
                    @(negedge clk); wvalid = 0;
                end
            join
            repeat (d_b) @(negedge clk);
            bready = 1;
            @(posedge clk); while (!bvalid) @(posedge clk);
            if (bresp !== 2'b00) check({30'd0, bresp}, 0, "BRESP");
            @(negedge clk); bready = 0;
        end
    endtask

    task axi_wr(input [17:0] a, input [31:0] d);
        axi_wr_x(a, d, 4'hF, 0, 0, 0);
    endtask

    task axi_rd(input [17:0] a, output [31:0] d);
        begin
            @(negedge clk); araddr = a; arvalid = 1;
            @(posedge clk); while (!arready) @(posedge clk);
            @(negedge clk); arvalid = 0; rready = 1;
            @(posedge clk); while (!rvalid) @(posedge clk);
            d = rdata;
            if (rresp !== 2'b00) check({30'd0, rresp}, 0, "RRESP");
            @(negedge clk); rready = 0;
        end
    endtask

    task expect_reg(input [17:0] a, input [31:0] exp, input [319:0] what);
        begin axi_rd(a, rd); check(rd, exp, what); end
    endtask

    task clear_status;
        begin axi_wr(A_STAT, 32'h3E); end
    endtask

    // tulisan yang harus ditolak: tidak ada pulsa load, STATUS sesuai, lalu dibersihkan
    task expect_reject(input [17:0] a, input [31:0] d, input [3:0] s,
                       input [31:0] st, input [319:0] what);
        begin
            p0 = pulses;
            axi_wr_x(a, d, s, 0, 0, 0);
            check(pulses - p0, 0, what);
            expect_reg(A_STAT, st, what);
            clear_status;
        end
    endtask

    task expect_accept(input [17:0] a, input integer np, input [16:0] last, input [319:0] what);
        begin
            p0 = pulses;
            axi_wr(a, 32'h44332211);
            check(pulses - p0, np, what);
            check({15'd0, last_addr[1]}, {15'd0, last}, what);
            expect_reg(A_STAT, 0, what);
        end
    endtask

    task load_image(input integer img);
        integer w, b;
        begin
            b = img * 3072;
            for (w = 0; w < 768; w = w + 1)
                axi_wr(A_IMG + w*4, {vin[b+4*w+3], vin[b+4*w+2], vin[b+4*w+1], vin[b+4*w]});
        end
    endtask

    task wait_done;
        begin
            axi_rd(A_STAT, rd);
            while (!rd[1]) begin repeat (200) @(negedge clk); axi_rd(A_STAT, rd); end
        end
    endtask

    task check_result(input integer img);
        integer c;
        begin
            for (c = 0; c < 4; c = c + 1) expect_reg(A_LOGIT + c*4, v7[img*4 + c], "LOGIT");
            expect_reg(A_PRED, {24'd0, vp[img]}, "PRED");
            expect_reg(A_CYC, EXP_CYCLES, "CYCLES");
        end
    endtask

    initial begin
        if (!$value$plusargs("DIR=%s", dir)) dir = "quant";
        if (!$value$plusargs("N=%d", N)) N = 2;
        $readmemh({dir, "/w.hex"}, wm);
        $readmemh({dir, "/p.hex"}, pm);
        $readmemh({dir, "/vec_input.hex"}, vin);
        $readmemh({dir, "/vec_L7_dense.hex"}, v7);
        $readmemh({dir, "/vec_pred.hex"}, vp);
        repeat (8) @(negedge clk); aresetn = 1; repeat (2) @(negedge clk);
        err0 = 0;

        // T1
        expect_reg(A_STAT, 0, "STATUS reset");
        expect_reg(A_ID, 32'h4C4E5435, "ID");
        expect_reg(A_CYC, 0, "CYCLES reset");
        report("T1 nilai reset dan ID");

        // T2: alamat di luar rentang dan register read-only
        expect_reject(A_PRED,    32'h1, 4'hF, ST_ERANGE, "tulis PRED (RO)");
        expect_reject(A_ID,      32'h1, 4'hF, ST_ERANGE, "tulis ID (RO)");
        expect_reject(18'h00028, 32'h1, 4'hF, ST_ERANGE, "0x00028");
        expect_reject(18'h00FFC, 32'h1, 4'hF, ST_ERANGE, "sebelum PARAM");
        expect_reject(18'h01900, 32'h1, 4'hF, ST_ERANGE, "sesudah PARAM");
        expect_reject(18'h01FFC, 32'h1, 4'hF, ST_ERANGE, "sebelum IMAGE");
        expect_reject(18'h02C00, 32'h1, 4'hF, ST_ERANGE, "sesudah IMAGE");
        expect_reject(18'h1FFFC, 32'h1, 4'hF, ST_ERANGE, "sebelum WEIGHT");
        expect_reject(18'h336A0, 32'h1, 4'hF, ST_ERANGE, "sesudah WEIGHT");
        expect_reject(18'h3FFFC, 32'h1, 4'hF, ST_ERANGE, "ujung ruang alamat");
        expect_reg(18'h3FFFC, 0, "baca tak terpetakan");
        report("T2 penolakan alamat di luar rentang");

        // T3: batas wilayah yang sah (isinya ditimpa lagi di T6)
        expect_accept(18'h01000, 1, 17'd0,     "PARAM awal");
        expect_accept(18'h018FC, 1, 17'd575,   "PARAM akhir");
        expect_accept(18'h02000, 4, 17'd3,     "IMAGE awal");
        expect_accept(18'h02BFC, 4, 17'd3071,  "IMAGE akhir");
        expect_accept(18'h20000, 4, 17'd3,     "WEIGHT awal");
        expect_accept(18'h3369C, 4, 17'd79519, "WEIGHT akhir");
        report("T3 batas wilayah sah");

        // T4: strobe
        p0 = pulses; axi_wr_x(A_IMG + 4, 32'hDDCCBBAA, 4'b0101, 0, 0, 0);
        check(pulses - p0, 2, "jumlah pulsa strb 0101");
        check({15'd0, last_addr[0]}, 4, "alamat byte 0"); check(last_data[0], 32'hAA, "data byte 0");
        check({15'd0, last_addr[1]}, 6, "alamat byte 2"); check(last_data[1], 32'hCC, "data byte 2");
        p0 = pulses; axi_wr_x(A_IMG, 32'h0, 4'b0000, 0, 0, 0);
        check(pulses - p0, 0, "strb 0000"); expect_reg(A_STAT, 0, "strb 0000 bukan error");
        expect_reject(A_PARAM, 32'h1, 4'b0011, ST_ESTRB, "PARAM strb parsial");
        report("T4 write strobe");

        // T5: urutan handshake
        p0 = pulses;
        axi_wr_x(A_IMG, 32'h04030201, 4'hF, 0, 5, 0);
        axi_wr_x(A_IMG, 32'h04030201, 4'hF, 5, 0, 0);
        axi_wr_x(A_IMG, 32'h04030201, 4'hF, 0, 0, 7);
        check(pulses - p0, 12, "pulsa handshake");
        expect_reg(A_STAT, 0, "STATUS");
        report("T5 AW dulu, W dulu, BREADY terlambat");

        // T6: muat data lalu start
        for (i = 0; i < 4970; i = i + 1)
            for (k = 0; k < 4; k = k + 1) axi_wr(A_WGT + i*16 + k*4, wm[i][32*k +: 32]);
        for (i = 0; i < 288; i = i + 1) begin
            axi_wr(A_PARAM + i*8,     pm[i][31:0]);
            axi_wr(A_PARAM + i*8 + 4, pm[i][63:32]);
        end
        load_image(0);
        expect_reg(A_STAT, 0, "STATUS setelah muat");
        axi_wr(A_CTRL, 32'h1);
        expect_reg(A_STAT, ST_BUSY, "busy setelah start");
        report("T6 muat data dan start");

        // T7: selama busy. Target = data yang baru dibaca belakangan (FC3, ujung citra)
        for (i = 0; i < 4; i = i + 1)
            expect_reject(A_WGT + 4884*16 + i*4, 32'h7F7F7F7F, 4'hF, ST_EBUSY | ST_BUSY, "WEIGHT saat busy");
        for (i = 0; i < 4; i = i + 1)
            expect_reject(18'h01880 + i*8, 32'h000FFFFF, 4'hF, ST_EBUSY | ST_BUSY, "PARAM saat busy");
        for (i = 0; i < 4; i = i + 1)
            expect_reject(A_IMG + 3056 + i*4, 32'hFFFFFFFF, 4'hF, ST_EBUSY | ST_BUSY, "IMAGE saat busy");
        expect_reject(A_CTRL, 32'h1, 4'hF, ST_EBUSY | ST_BUSY, "start saat busy");
        expect_reject(18'h336A0, 32'h1, 4'hF, ST_ERANGE | ST_BUSY, "luar rentang saat busy");
        expect_reg(A_ID, 32'h4C4E5435, "baca saat busy");
        report("T7 penolakan saat busy");

        // T8: hasil harus tidak terpengaruh
        wait_done;
        expect_reg(A_STAT, ST_DONE, "STATUS selesai");
        check_result(0);
        expect_reg(A_STAT, ST_DONE, "done bertahan");
        axi_wr(A_STAT, ST_DONE);
        expect_reg(A_STAT, 0, "done W1C");
        report("T8 hasil citra 0, CYCLES, done sticky");

        // T9: error bertahan melewati inferensi, bobot/parameter tidak dimuat ulang
        axi_wr(18'h00028, 32'h1);
        for (n = 0; n < N; n = n + 1) begin
            load_image(n);
            axi_wr(A_CTRL, 32'h1);
            wait_done;
            expect_reg(A_STAT, ST_DONE | ST_ERANGE, "error sticky");
            check_result(n);
            $display("  citra %0d selesai, total error %0d", n, errors);
        end
        clear_status;
        expect_reg(A_STAT, 0, "bersih");
        report("T9 inferensi berulang tanpa muat ulang bobot");

        check(leaks, 0, "pulsa load saat busy");
        report("T10 tidak ada pulsa load saat busy");

        if (errors == 0) $display("LULUS AXI: %0d pemeriksaan, 0 error", checks);
        else             $display("GAGAL AXI: %0d error dari %0d pemeriksaan", errors, checks);
        $finish;
    end
endmodule
