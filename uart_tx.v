

module uart_tx #(
    parameter CLK_FREQ  = 50_000_000,   // 50 MHz default
    parameter BAUD_RATE = 9600          // 9600 baud default
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       tx_start,
    input  wire [7:0] tx_data,
    output reg        tx,
    output reg        tx_busy,
    output reg        tx_done
);

    // --------------------------------------------------------
    //  Baud rate divider
    //  Number of clock cycles for one UART bit period
    // --------------------------------------------------------
    localparam BAUD_DIV = CLK_FREQ / BAUD_RATE;  // e.g. 50M/9600 = 5208

  
    localparam [1:0]
        IDLE  = 2'b00,
        START = 2'b01,
        DATA  = 2'b10,
        STOP  = 2'b11;

    // --------------------------------------------------------
    //  Internal registers
    // --------------------------------------------------------
    reg [1:0]  state;          // current FSM state
    reg [12:0] baud_cnt;       // counts clock ticks per bit (needs ~13 bits for 5208)
    reg [2:0]  bit_idx;        // which data bit we are sending (0–7)
    reg [7:0]  shift_reg;      // holds the byte being transmitted

    // --------------------------------------------------------
    //  Baud tick — goes HIGH for exactly one clock every bit period
    // --------------------------------------------------------
    wire baud_tick = (baud_cnt == BAUD_DIV - 1);


    always @(posedge clk) begin
        if (rst) begin
            state     <= IDLE;
            baud_cnt  <= 0;
            bit_idx   <= 0;
            shift_reg <= 8'b0;
            tx        <= 1'b1;   // idle line is HIGH
            tx_busy   <= 1'b0;
            tx_done   <= 1'b0;
        end else begin
            // Default: clear tx_done every cycle (it is a one-clock pulse)
            tx_done <= 1'b0;

            case (state)

                // ---- IDLE ---------
                IDLE: begin
                    tx      <= 1'b1;   // keep line HIGH
                    tx_busy <= 1'b0;
                    baud_cnt <= 0;
                    bit_idx  <= 0;

                    if (tx_start) begin
                        shift_reg <= tx_data;   // latch data
                        tx_busy   <= 1'b1;
                        state     <= START;
                    end
                end

                // ---- START bit -----------------
                //  Drive line LOW for one full bit period
                START: begin
                    tx <= 1'b0;

                    if (baud_tick) begin
                        baud_cnt <= 0;
                        state    <= DATA;
                    end else begin
                        baud_cnt <= baud_cnt + 1;
                    end
                end

                // ---- DATA bits -------------
                //  Send 8 bits, LSB first, one per bit period
                DATA: begin
                    tx <= shift_reg[bit_idx];   // drive current bit

                    if (baud_tick) begin
                        baud_cnt <= 0;
                        if (bit_idx == 3'd7) begin
                            bit_idx <= 0;
                            state   <= STOP;
                        end else begin
                            bit_idx <= bit_idx + 1;
                        end
                    end else begin
                        baud_cnt <= baud_cnt + 1;
                    end
                end

                // ---- STOP bit -----------------
                //  Drive line HIGH for one full bit period
                STOP: begin
                    tx <= 1'b1;

                    if (baud_tick) begin
                        baud_cnt <= 0;
                        tx_done  <= 1'b1;   // one-clock done pulse
                        tx_busy  <= 1'b0;
                        state    <= IDLE;
                    end else begin
                        baud_cnt <= baud_cnt + 1;
                    end
                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule
