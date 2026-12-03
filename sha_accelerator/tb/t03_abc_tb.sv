`timescale 1ns/1ps

module t03_abc_tb;
    logic clk = 1'b0;
    logic n_rst, START_MESSAGE, START_HASH, DATA_VALID;
    logic MESSAGE_READY, DATA_READY, BLOCK_VALID, BLOCK_READY;
    logic LENGTH_ERROR, DIGEST_VALID;
    logic [5:0] message_length;
    logic [31:0] data_in;
    logic [511:0] padded_text;
    logic [255:0] digest;

    localparam logic [255:0] EXPECTED =
        256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;

    always #20 clk = ~clk;

    t03_pre_processing pre (
        .clk(clk), .n_rst(n_rst),
        .START_MESSAGE(START_MESSAGE), .message_length(message_length),
        .MESSAGE_READY(MESSAGE_READY),
        .data_in(data_in), .DATA_VALID(DATA_VALID), .DATA_READY(DATA_READY),
        .padded_text(padded_text), .BLOCK_VALID(BLOCK_VALID),
        .BLOCK_READY(BLOCK_READY), .LENGTH_ERROR(LENGTH_ERROR)
    );

    t03_accelerator dut (
        .clk(clk), .n_rst(n_rst),
        .START_HASH(START_HASH),
        .BLOCK_VALID(BLOCK_VALID), .padded_text(padded_text),
        .BLOCK_READY(BLOCK_READY),
        .digest(digest), .DIGEST_VALID(DIGEST_VALID)
    );

    initial begin
        n_rst = 1'b0;
        START_MESSAGE = 1'b0;
        START_HASH = 1'b0;
        DATA_VALID = 1'b0;
        message_length = '0;
        data_in = '0;
        repeat (2) @(negedge clk);
        n_rst = 1'b1;
        @(negedge clk);

        if (MESSAGE_READY !== 1'b1)
            $fatal(1, "Preprocessing is not ready");
        message_length = 6'd3;
        START_MESSAGE = 1'b1;
        START_HASH = 1'b1;
        @(negedge clk);
        START_MESSAGE = 1'b0;
        START_HASH = 1'b0;

        if (DATA_READY !== 1'b1)
            $fatal(1, "Preprocessing is not accepting data");
        data_in = 32'h61626300;
        DATA_VALID = 1'b1;
        @(negedge clk);
        DATA_VALID = 1'b0;
        if (LENGTH_ERROR !== 1'b0)
            $fatal(1, "Preprocessing rejected the message length");

        wait (DIGEST_VALID === 1'b1);
        @(negedge clk);
        $display("Message:   abc (3 bytes)");
        $display("Expected:  %064h", EXPECTED);
        $display("Your hash: %064h", digest);
        if (digest !== EXPECTED)
            $fatal(1, "FAIL: abc digest does not match");
        $display("PASS: abc digest matches.");
        $finish;
    end

    initial begin
        #5000;
        $fatal(1, "TIMEOUT: no completed hash within 5 us");
    end
endmodule
