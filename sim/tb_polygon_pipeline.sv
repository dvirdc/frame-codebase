// End-to-end pipeline test: raw SPI operand byte stream -> polygon_spi_decoder
// -> polygon_engine -> pixels. Feeds the EXACT bytes the Lua probe sends
// (frame.fpga_write(0x15, ...)) and verifies the triangle is filled. This
// covers the byte-parsing bug the on-glasses probe exposed.
`timescale 1ns/1ps

module tb_polygon_pipeline;
    logic        clk = 0;
    logic [7:0]  op_code_in = 0;
    logic [7:0]  operand_in = 0;
    logic        operand_valid_in = 0;
    logic [31:0] operand_count_in = 0;

    // decoder -> engine
    logic [7:0]  vertex_count;
    logic [3:0]  color_index;
    logic [9:0]  focal_length;
    logic [9:0]  xv, yv, zv;
    logic        enable, data_valid;

    logic        reset_n = 0;
    logic        pw_en;
    logic [17:0] pw_addr;
    logic [3:0]  pw_data;

    polygon_spi_decoder #(.OPCODE(8'h15)) dec (
        .spi_clock_in(clk),
        .op_code_in(op_code_in),
        .operand_in(operand_in),
        .operand_valid_in(operand_valid_in),
        .operand_count_in(operand_count_in),
        .vertex_count_out(vertex_count),
        .color_index_out(color_index),
        .focal_length_out(focal_length),
        .x_vertex_out(xv),
        .y_vertex_out(yv),
        .z_vertex_out(zv),
        .enable_out(enable),
        .data_valid_out(data_valid)
    );

    polygon_engine eng (
        .clock_in(clk),
        .reset_n_in(reset_n),
        .enable_in(enable),
        .vertex_count_in(vertex_count),
        .color_index_in(color_index),
        .focal_length_in(focal_length),
        .x_vertex_in(xv),
        .y_vertex_in(yv),
        .z_vertex_in(zv),
        .data_valid_in(data_valid),
        .pixel_write_enable_out(pw_en),
        .pixel_write_address_out(pw_addr),
        .pixel_write_data_out(pw_data)
    );

    always #5 clk = ~clk;

    bit fb [0:262143];
    int set_count = 0;
    int bad_color = 0;
    always @(posedge clk) begin
        if (pw_en) begin
            if (!fb[pw_addr]) set_count++;
            fb[pw_addr] = 1'b1;
            if (pw_data !== 4'd5) bad_color++;
        end
    end
    function automatic bit getpx(input int x, input int y);
        return fb[y*640 + x];
    endfunction

    // Drive one SPI operand byte for a full clock (latched on negedge).
    task automatic op(input [31:0] cnt, input [7:0] b);
        @(negedge clk);
        op_code_in = 8'h15; operand_valid_in = 1;
        operand_count_in = cnt; operand_in = b;
        @(posedge clk);
    endtask

    // The exact 22-byte payload from lua/poly_probe_app.lua.
    initial begin
        reset_n = 0;
        repeat (4) @(negedge clk);
        reset_n = 1;

        op(0,  8'd3);          // vertex_count = 3
        op(1,  8'd5);          // color_index = 5
        op(2,  8'd0);          // focal_hi (focal=100)
        op(3,  8'd100);        // focal_lo
        // v0 (300,100,100)
        op(4,  8'd1); op(5,  8'd44);  op(6,  8'd0); op(7,  8'd100); op(8, 8'd0); op(9,  8'd100);
        // v1 (150,300,100)
        op(10, 8'd0); op(11, 8'd150); op(12, 8'd1); op(13, 8'd44);  op(14,8'd0); op(15, 8'd100);
        // v2 (450,300,100)
        op(16, 8'd1); op(17, 8'd194); op(18, 8'd1); op(19, 8'd44);  op(20,8'd0); op(21, 8'd100);

        // End of transfer.
        @(negedge clk);
        operand_valid_in = 0; op_code_in = 0;

        repeat (120000) @(posedge clk);

        begin : checks
            bit pass = 1;
            if (!getpx(300,233)) begin $display("FAIL: centroid empty"); pass=0; end
            if (!getpx(300,150)) begin $display("FAIL: (300,150) empty"); pass=0; end
            if (!getpx(240,260)) begin $display("FAIL: (240,260) empty"); pass=0; end
            if (getpx(50,50))    begin $display("FAIL: (50,50) filled"); pass=0; end
            if (getpx(300,90))   begin $display("FAIL: above apex filled"); pass=0; end
            if (bad_color != 0)  begin $display("FAIL: %0d wrong-color px", bad_color); pass=0; end
            $display("INFO: filled pixels = %0d (expect ~30000)", set_count);
            if (set_count < 20000 || set_count > 40000) begin $display("FAIL: area %0d", set_count); pass=0; end
            if (pass) $display("RESULT: PASS - byte-stream -> decoder -> engine fills the triangle");
            else      $display("RESULT: FAIL");
        end
        $finish;
    end

    initial begin
        #6000000;
        $display("RESULT: FAIL - timeout");
        $finish;
    end
endmodule
