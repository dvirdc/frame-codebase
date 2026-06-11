/*
 * Decodes the GRAPHICS_DRAW_POLYGON (0x15) SPI operand stream into clean
 * polygon-engine inputs.
 *
 * Operand layout (one byte per SPI operand):
 *   [0] vertex_count
 *   [1] color_index (low nibble)
 *   [2] focal_length[9:8]
 *   [3] focal_length[7:0]
 *   then per vertex: x_hi,x_lo, y_hi,y_lo, z_hi,z_lo   (10-bit coords)
 *
 * Fixes vs the original inline parsing in graphics.sv:
 *   - data_valid pulses ONCE per complete vertex (on its z_lo byte), not once
 *     per byte (which made the engine capture partial-byte garbage).
 *   - enable pulses once, right after the header.
 *   - the z low byte is presented combinationally so a full (x,y,z) is valid
 *     on the same cycle as data_valid.
 *
 * CERN Open Hardware Licence Version 2 - Permissive
 */

module polygon_spi_decoder #(
    parameter [7:0] OPCODE = 8'h15
) (
    input  logic        spi_clock_in,

    input  logic [7:0]  op_code_in,
    input  logic [7:0]  operand_in,
    input  logic        operand_valid_in,
    input  logic [31:0] operand_count_in,

    output logic [7:0]  vertex_count_out,
    output logic [3:0]  color_index_out,
    output logic [9:0]  focal_length_out,
    output logic [9:0]  x_vertex_out,
    output logic [9:0]  y_vertex_out,
    output logic [9:0]  z_vertex_out,
    output logic        enable_out,       // one pulse, after the header
    output logic        data_valid_out    // one pulse per complete vertex
);

    logic [7:0] vertex_count;
    logic [3:0] color_index;
    logic [9:0] focal_length;
    logic [9:0] x_vertex;
    logic [9:0] y_vertex;
    logic [9:0] z_vertex;   // only [9:8] (z_hi) latched here; z_lo added comb

    wire is_poly = (op_code_in == OPCODE) && operand_valid_in;

    // Byte assembly (negedge SPI clock, matching the rest of graphics.sv).
    always_ff @(negedge spi_clock_in) begin
        if (is_poly) begin
            case (operand_count_in)
                32'd0: vertex_count      <= operand_in;
                32'd1: color_index       <= operand_in[3:0];
                32'd2: focal_length[9:8] <= operand_in[1:0];
                32'd3: focal_length[7:0] <= operand_in;
                default: begin
                    if (operand_count_in >= 4) begin
                        case ((operand_count_in - 4) % 6)
                            0: x_vertex[9:8] <= operand_in[1:0];
                            1: x_vertex[7:0] <= operand_in;
                            2: y_vertex[9:8] <= operand_in[1:0];
                            3: y_vertex[7:0] <= operand_in;
                            4: z_vertex[9:8] <= operand_in[1:0];
                            // case 5 (z_lo) is presented combinationally below
                        endcase
                    end
                end
            endcase
        end
    end

    // Present the z low byte combinationally so the full vertex is valid on
    // the data_valid pulse (the latched byte wouldn't be ready in time).
    always_comb begin
        z_vertex_out = {z_vertex[9:8], 8'b0};
        if (is_poly && operand_count_in >= 4 && ((operand_count_in - 4) % 6) == 5)
            z_vertex_out = {z_vertex[9:8], operand_in};
    end

    assign vertex_count_out = vertex_count;
    assign color_index_out  = color_index;
    assign focal_length_out = focal_length;
    assign x_vertex_out     = x_vertex;
    assign y_vertex_out     = y_vertex;

    // One enable pulse once the header (count, color, focal) is in.
    always_comb enable_out = is_poly && (operand_count_in == 3);

    // One data_valid pulse per complete vertex, on its final (z_lo) byte.
    always_comb data_valid_out =
        is_poly && operand_count_in >= 4 && ((operand_count_in - 4) % 6) == 5;

endmodule
