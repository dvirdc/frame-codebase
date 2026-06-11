// Self-checking testbench for the (fixed) FPGA polygon engine.
// Drives 3 vertices and verifies the engine fills the triangle: interior
// pixels set, exterior clear, total area sane. Run with verilator --binary.
`timescale 1ns/1ps

module tb_polygon_engine;
    logic        clock_in = 0;
    logic        reset_n_in = 0;
    logic        enable_in = 0;
    logic [7:0]  vertex_count_in = 0;
    logic [3:0]  color_index_in = 0;
    logic [9:0]  focal_length_in = 0;
    logic [9:0]  x_vertex_in = 0, y_vertex_in = 0, z_vertex_in = 0;
    logic        data_valid_in = 0;
    logic        pixel_write_enable_out;
    logic [17:0] pixel_write_address_out;
    logic [3:0]  pixel_write_data_out;

    polygon_engine dut (
        .clock_in(clock_in),
        .reset_n_in(reset_n_in),
        .enable_in(enable_in),
        .vertex_count_in(vertex_count_in),
        .color_index_in(color_index_in),
        .focal_length_in(focal_length_in),
        .x_vertex_in(x_vertex_in),
        .y_vertex_in(y_vertex_in),
        .z_vertex_in(z_vertex_in),
        .data_valid_in(data_valid_in),
        .pixel_write_enable_out(pixel_write_enable_out),
        .pixel_write_address_out(pixel_write_address_out),
        .pixel_write_data_out(pixel_write_data_out)
    );

    always #5 clock_in = ~clock_in;

    // Frame buffer model (640x400) and capture of the engine's pixel writes.
    bit fb [0:262143];
    int set_count = 0;
    int bad_color = 0;

    always @(posedge clock_in) begin
        if (pixel_write_enable_out) begin
            if (!fb[pixel_write_address_out]) set_count++;
            fb[pixel_write_address_out] = 1'b1;
            if (pixel_write_data_out !== color_index_in) bad_color++;
        end
    end

    function automatic bit getpx(input int x, input int y);
        return fb[y*640 + x];
    endfunction

    task automatic send_vertex(input [9:0] x, input [9:0] y, input [9:0] z);
        @(negedge clock_in);
        x_vertex_in = x; y_vertex_in = y; z_vertex_in = z;
        data_valid_in = 1;
        @(negedge clock_in);
        data_valid_in = 0;
    endtask

    initial begin
        reset_n_in = 0;
        repeat (4) @(negedge clock_in);
        reset_n_in = 1;
        @(negedge clock_in);

        // Header: triangle, color index 5, focal_length 100.
        vertex_count_in = 3;
        color_index_in  = 5;
        focal_length_in = 100;

        // Enable pulse (engine latches vertex_count, enters COLLECTING).
        @(negedge clock_in); enable_in = 1;
        @(negedge clock_in); enable_in = 0;

        // z = focal_length = 100 -> identity projection (proj = coord).
        send_vertex(300, 100, 100);  // apex
        send_vertex(150, 300, 100);  // bottom-left
        send_vertex(450, 300, 100);  // bottom-right

        // Let it rasterize the bounding box (~301*201 pixels @ 1/clk).
        repeat (120000) @(posedge clock_in);

        begin : checks
            bit pass = 1;
            // Interior points must be filled.
            if (!getpx(300,233)) begin $display("FAIL: centroid (300,233) empty"); pass=0; end
            if (!getpx(300,150)) begin $display("FAIL: (300,150) empty"); pass=0; end
            if (!getpx(300,290)) begin $display("FAIL: (300,290) empty"); pass=0; end
            if (!getpx(240,260)) begin $display("FAIL: (240,260) empty"); pass=0; end
            // Exterior points must be clear.
            if (getpx(50,50))    begin $display("FAIL: (50,50) filled"); pass=0; end
            if (getpx(600,350))  begin $display("FAIL: (600,350) filled"); pass=0; end
            if (getpx(300,90))   begin $display("FAIL: (300,90) above apex filled"); pass=0; end
            if (getpx(160,150))  begin $display("FAIL: (160,150) left of edge filled"); pass=0; end
            // Color must match.
            if (bad_color != 0)  begin $display("FAIL: %0d pixels wrong color", bad_color); pass=0; end
            // Area sanity (true triangle area = 0.5*300*200 = 30000).
            $display("INFO: filled pixels = %0d (expect ~30000)", set_count);
            if (set_count < 20000 || set_count > 40000) begin $display("FAIL: area %0d out of range", set_count); pass=0; end

            if (pass) $display("RESULT: PASS - polygon engine fills the triangle correctly");
            else      $display("RESULT: FAIL");
        end
        $finish;
    end

    // Safety timeout.
    initial begin
        #6000000;
        $display("RESULT: FAIL - timeout (engine never finished)");
        $finish;
    end
endmodule
