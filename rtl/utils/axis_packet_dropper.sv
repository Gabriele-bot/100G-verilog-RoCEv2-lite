`resetall `timescale 1ns / 1ps `default_nettype none
// packets will be dropped down stream, here it is just marked as bad
module axis_packet_dropper #(
    parameter DATA_WIDTH = 64,
    // CRC-32 polynomial of the PRNG (default IEEE 802.3, primitive -> period 2^32-1)
    parameter [31:0] CRC_POLY = 32'h04C11DB7,
    // PRNG seed, must be non-zero
    parameter [31:0] CRC_INIT = 32'hDEADBEEF
) (
    input wire clk,
    input wire rst,

    // P(drop) = drop_threshold / 2^32 (0 = never drop), can change at runtime
    input wire [31:0] drop_threshold,

    input  wire [DATA_WIDTH-1:0]   s_axis_tdata,
    input  wire [DATA_WIDTH/8-1:0] s_axis_tkeep,
    input  wire                    s_axis_tvalid,
    output wire                    s_axis_tready,
    input  wire                    s_axis_tlast,
    input  wire                    s_axis_tuser,

    output wire [DATA_WIDTH-1:0]   m_axis_tdata,
    output wire [DATA_WIDTH/8-1:0] m_axis_tkeep,
    output wire                    m_axis_tvalid,
    input  wire                    m_axis_tready,
    output wire                    m_axis_tlast,
    output wire                    m_axis_tuser
);

    // ------------------------------------------------------------------
    // PRNG
    // ------------------------------------------------------------------
    wire [31:0] prng;
    reg [31:0] prng_reg;

    CRC32_block #(
        .CRC_POLY      (CRC_POLY),
        .CRC_INIT      (CRC_INIT),
        .REVERSE_INPUT (1'b0),
        .REVERSE_RESULT(1'b0),
        .FINXOR        (32'h0)
    ) CRC32_block_instance (
        .clk(clk),
        .rst(rst),
        .data_in(prng_reg),
        .crcout(prng)
    );

    // registered comparison: the decision is one cycle old, still uniform
    reg drop_cmp_r = 1'b0;
    always @(posedge clk) drop_cmp_r <= (prng < drop_threshold);

    // ------------------------------------------------------------------
    // Per-packet decision: taken on first beat, held until tlast
    // ------------------------------------------------------------------
    reg s_tready_reg = 1'b0;
    wire s_beat = s_axis_tvalid && s_tready_reg;

    reg  in_packet = 1'b0;
    reg  drop_r    = 1'b0;
    wire drop_packet = in_packet ? drop_r : drop_cmp_r;

    always @(posedge clk) begin
        if (rst) begin
            in_packet <= 1'b0;
            drop_r    <= 1'b0;
            prng_reg  <= CRC_INIT; 
        end else if (s_beat) begin
            if (s_axis_tlast) in_packet <= 1'b0;
            else begin
                in_packet <= 1'b1;
                drop_r    <= drop_packet;
            end
            prng_reg <= prng;
        end
    end

    wire s_tuser_mod = s_axis_tuser | (s_axis_tlast & drop_packet);

    // ------------------------------------------------------------------
    // Registered AXI-Stream slice (output reg + skid reg)
    // ------------------------------------------------------------------
    reg m_tvalid_reg = 1'b0, temp_tvalid_reg = 1'b0;
    reg [DATA_WIDTH-1:0]   m_tdata_reg, temp_tdata_reg;
    reg [DATA_WIDTH/8-1:0] m_tkeep_reg, temp_tkeep_reg;
    reg m_tlast_reg, temp_tlast_reg;
    reg m_tuser_reg, temp_tuser_reg;

    wire s_tready_early = m_axis_tready || (!temp_tvalid_reg && (!m_tvalid_reg || !s_axis_tvalid));

    reg m_tvalid_next, temp_tvalid_next;
    reg store_in_to_out, store_in_to_temp, store_temp_to_out;

    always @* begin
        m_tvalid_next     = m_tvalid_reg;
        temp_tvalid_next  = temp_tvalid_reg;
        store_in_to_out   = 1'b0;
        store_in_to_temp  = 1'b0;
        store_temp_to_out = 1'b0;
        if (s_tready_reg) begin
            if (m_axis_tready || !m_tvalid_reg) begin
                m_tvalid_next   = s_axis_tvalid;
                store_in_to_out = 1'b1;
            end else begin
                temp_tvalid_next = s_axis_tvalid;
                store_in_to_temp = 1'b1;
            end
        end else if (m_axis_tready) begin
            m_tvalid_next     = temp_tvalid_reg;
            temp_tvalid_next  = 1'b0;
            store_temp_to_out = 1'b1;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            s_tready_reg    <= 1'b0;
            m_tvalid_reg    <= 1'b0;
            temp_tvalid_reg <= 1'b0;
        end else begin
            s_tready_reg    <= s_tready_early;
            m_tvalid_reg    <= m_tvalid_next;
            temp_tvalid_reg <= temp_tvalid_next;
        end

        if (store_in_to_out) begin
            m_tdata_reg <= s_axis_tdata;
            m_tkeep_reg <= s_axis_tkeep;
            m_tlast_reg <= s_axis_tlast;
            m_tuser_reg <= s_tuser_mod;
        end else if (store_temp_to_out) begin
            m_tdata_reg <= temp_tdata_reg;
            m_tkeep_reg <= temp_tkeep_reg;
            m_tlast_reg <= temp_tlast_reg;
            m_tuser_reg <= temp_tuser_reg;
        end

        if (store_in_to_temp) begin
            temp_tdata_reg <= s_axis_tdata;
            temp_tkeep_reg <= s_axis_tkeep;
            temp_tlast_reg <= s_axis_tlast;
            temp_tuser_reg <= s_tuser_mod;
        end
    end

    assign s_axis_tready = s_tready_reg;
    assign m_axis_tdata  = m_tdata_reg;
    assign m_axis_tkeep  = m_tkeep_reg;
    assign m_axis_tvalid = m_tvalid_reg;
    assign m_axis_tlast  = m_tlast_reg;
    assign m_axis_tuser  = m_tuser_reg;

endmodule

`resetall
