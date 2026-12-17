`timescale 1ns/1ps

// Model only the PS boundary. The real RS5 executes the UART_RX example.
module kria_ps_wrapper (
    output logic pl_clk    = 0,
    output logic pl_resetn = 0,
    input  wire  uart0_rxd,
    output logic uart0_txd = 1
);
    always #5 pl_clk = !pl_clk;
    initial #1000 pl_resetn = 1;
endmodule

module uart_tb;
    localparam real BIT_NS = 1e9 / 115200;
    logic rx = 1;
    wire tx;
    RS5_KRIA_TOP dut (.pmod_uart_rx(rx), .pmod_uart_tx(tx));

    always @(posedge dut.pl_clk) begin
        if (dut.pl_resetn && tx !== dut.ps_wrapper.uart0_rxd)
            $fatal(1, "PMOD and EMIO outputs differ");
    end

    task automatic send(input bit pmod, input logic [7:0] data);
        logic [9:0] frame;
        frame = {1'b1, data, 1'b0};
        for (int i = 0; i < 10; i++) begin
            if (pmod) rx = frame[i];
            else dut.ps_wrapper.uart0_txd = frame[i];
            #(BIT_NS);
        end
    endtask

    task automatic check_echo(input logic [7:0] data);
        logic [9:0] frame;
        @(negedge tx);
        #(BIT_NS / 2);
        for (int i = 0; i < 10; i++) begin
            frame[i] = tx;
            #(BIT_NS);
        end
        if (frame !== {1'b1, data, 1'b0})
            $fatal(1, "Expected 8N1 echo of %h, received %b", data, frame);
    endtask

    task automatic exchange(input bit pmod, input logic [7:0] data);
        fork
            send(pmod, data);
            check_echo(data);
        join
    endtask

    initial begin
        @(posedge dut.pl_resetn);
        #7700;
        exchange(1, 8'h53);
        exchange(0, 8'ha6);
        exchange(1, 8'h00);
        exchange(0, 8'hff);
        $display("\nPASS KR260 UART echo over PMOD and EMIO");
        $finish;
    end

    initial #1200000 $fatal(1, "Timed out waiting for UART echo");
endmodule
