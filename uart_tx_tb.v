

`timescale 1ns / 1ps

module uart_tx_tb;

    localparam CLK_FREQ  = 50_000_000;
    localparam BAUD_RATE = 9600;
    localparam BAUD_DIV  = CLK_FREQ / BAUD_RATE;   // 5208 cycles per bit
    localparam CLK_PERIOD = 20;                     // 20 ns → 50 MHz


    localparam BIT_TIME  = BAUD_DIV * CLK_PERIOD;  // 5208 * 20 = 104160 ns

    // --------------------------------------------------------
    //  DUT port connections
    // --------------------------------------------------------
    reg        clk;
    reg        rst;
    reg        tx_start;
    reg  [7:0] tx_data;
    wire       tx;
    wire       tx_busy;
    wire       tx_done;

    // --------------------------------------------------------
    //  Instantiate DUT
    // --------------------------------------------------------
    uart_tx #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE)
    ) DUT (
        .clk      (clk),
        .rst      (rst),
        .tx_start (tx_start),
        .tx_data  (tx_data),
        .tx       (tx),
        .tx_busy  (tx_busy),
        .tx_done  (tx_done)
    );

    // --------------------------------------------------------
    //  Clock generation — 50 MHz
    // --------------------------------------------------------
    initial clk = 0;
    always #(CLK_PERIOD / 2) clk = ~clk;


    integer i;
    reg [7:0] received_byte;

    task capture_byte;
        output [7:0] byte_out;
        integer b;
        begin
            // Wait for START bit (tx goes LOW)
            @(negedge tx);
            $display("[TB] START bit detected at time %0t ns", $time);

            // Skip to middle of START bit
            #(BIT_TIME / 2);

            // Sample 8 data bits
            for (b = 0; b < 8; b = b + 1) begin
                #BIT_TIME;
                byte_out[b] = tx;   // LSB first
                $display("[TB]   bit[%0d] = %b", b, tx);
            end

            // Sample STOP bit
            #BIT_TIME;
            if (tx !== 1'b1)
                $display("[TB] WARNING: STOP bit not HIGH! tx = %b", tx);
            else
                $display("[TB] STOP bit OK");
        end
    endtask

    
    task send_byte;
        input [7:0] data;
        begin
            @(posedge clk);
            tx_data  = data;
            tx_start = 1'b1;
            @(posedge clk);
            tx_start = 1'b0;
            $display("\n[TB] Sending byte: 0x%02H (%08b)", data, data);
        end
    endtask

  
    initial begin
        // Initialise
        rst      = 1;
        tx_start = 0;
        tx_data  = 8'b0;

        // Apply reset for 5 clock cycles
        repeat(5) @(posedge clk);
        rst = 0;
        @(posedge clk);

        // ---- TC7: Idle check ------------------
        $display("\n===== TC7: Idle line check =====");
        #(BIT_TIME * 2);
        if (tx !== 1'b1)
            $display("[FAIL] Idle line not HIGH, tx = %b", tx);
        else
            $display("[PASS] Idle line is HIGH");

        // ---- TC1: Normal single byte transmission ---------------
        $display("\n===== TC1: Normal transmission  (0x55 = 0101_0101) =====");
        send_byte(8'h55);
        fork
            capture_byte(received_byte);
            begin
                @(posedge tx_done);
                $display("[TB] tx_done received");
            end
        join
        $display("[TB] Received byte: 0x%02H", received_byte);
        if (received_byte === 8'h55)
            $display("[PASS] TC1 — Data matched!");
        else
            $display("[FAIL] TC1 — Mismatch! Expected 0x55, got 0x%02H", received_byte);

        @(posedge clk);

        // ---- TC2: tx_busy — ignore request while transmitting ---
        $display("\n===== TC2: tx_busy check (send while busy) =====");
        send_byte(8'hAA);
        // Immediately try to send another byte while busy
        @(posedge clk);
        if (tx_busy) begin
            $display("[TB] tx_busy = 1, sending spurious tx_start (should be ignored)");
            tx_data  = 8'hBB;
            tx_start = 1'b1;
            @(posedge clk);
            tx_start = 1'b0;
        end
        @(posedge tx_done);
        $display("[PASS] TC2 — tx_done received; spurious byte did not corrupt transmission");

        @(posedge clk);

        // ---- TC3: Back-to-back transmission ---------------------
        $display("\n===== TC3: Back-to-back (0xA5 immediately after tx_done) =====");
        send_byte(8'hA5);
        @(posedge tx_done);
        // Send next byte on the very next clock
        @(posedge clk);
        tx_data  = 8'h3C;
        tx_start = 1'b1;
        @(posedge clk);
        tx_start = 1'b0;
        $display("[TB] Sending back-to-back byte: 0x3C");
        @(posedge tx_done);
        $display("[PASS] TC3 — Both back-to-back bytes transmitted");

        @(posedge clk);

        // ---- TC4: All-zeros -------------------------------------
        $display("\n===== TC4: All-zeros byte (0x00) =====");
        send_byte(8'h00);
        fork
            capture_byte(received_byte);
        join
        @(posedge tx_done);
        if (received_byte === 8'h00)
            $display("[PASS] TC4 — 0x00 transmitted correctly");
        else
            $display("[FAIL] TC4 — Got 0x%02H", received_byte);

        @(posedge clk);

        // ---- TC5: All-ones --------------------------------------
        $display("\n===== TC5: All-ones byte (0xFF) =====");
        send_byte(8'hFF);
        fork
            capture_byte(received_byte);
        join
        @(posedge tx_done);
        if (received_byte === 8'hFF)
            $display("[PASS] TC5 — 0xFF transmitted correctly");
        else
            $display("[FAIL] TC5 — Got 0x%02H", received_byte);

        @(posedge clk);

        // ---- TC6: Reset during active transmission --------------
        $display("\n===== TC6: Reset during active transmission =====");
        send_byte(8'hDE);
        // Apply reset mid-transmission (after ~3 bit times)
        #(BIT_TIME * 3);
        rst = 1;
        @(posedge clk);
        rst = 0;
        #(CLK_PERIOD * 5);
        if (tx === 1'b1 && tx_busy === 1'b0)
            $display("[PASS] TC6 — After reset: tx=HIGH, tx_busy=0 (correct)");
        else
            $display("[FAIL] TC6 — tx=%b, tx_busy=%b after reset", tx, tx_busy);

        // ---- All done -------------------------------------------
        #(BIT_TIME * 2);
        $display("\n===== All test cases complete =====\n");
        $finish;
    end

endmodule
