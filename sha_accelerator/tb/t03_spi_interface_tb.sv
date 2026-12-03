`timescale 1ns/1ps
module t03_spi_interface_tb;
    reg clk = 0, n_rst = 0, cs = 0, sclk = 0, mosi = 0;
    wire miso, done, input_ready;
    wire [63:0] message_length_bits;
    wire start_valid, data_valid, digest_ready;
    wire [31:0] data_out;
    reg start_ready = 1, data_ready = 1, digest_valid = 0;
    reg [255:0] digest = 256'h000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f;
    reg [255:0] received;
    integer words_seen = 0;
    always #5 clk = ~clk;
    t03_spi_interface dut (.*);

    always @(posedge clk) if (data_valid && data_ready) begin
        if (words_seen == 0 && data_out !== 32'h61626364) $fatal(1, "word 0 %h", data_out);
        if (words_seen == 1 && data_out !== 32'h65000000) $fatal(1, "word 1 %h", data_out);
        words_seen <= words_seen + 1;
    end
    task send_bit(input bit b);
        begin mosi = b; #80; sclk = 1; #80; sclk = 0; end
    endtask
    task send_byte(input [7:0] b);
        begin for (integer i=7; i>=0; i=i-1) send_bit(b[i]); end
    endtask
    task header(input [63:0] bits);
        begin for (integer i=7; i>=0; i=i-1) send_byte(bits >> (i*8)); end
    endtask
    task supply_digest;
        begin wait(digest_ready); @(negedge clk); digest_valid = 1;
              @(negedge clk); digest_valid = 0; wait(done); end
    endtask
    task read_digest;
        begin
            received = 0;
            for (integer i=0; i<256; i=i+1) begin
                #80; sclk=1; #80; received = {received[254:0], miso}; sclk=0;
            end
            #100;
            if (received !== digest) $fatal(1, "bad digest %h", received);
        end
    endtask
    initial begin
        #30; n_rst=1; #100; cs=1; #100;
        header(40); wait(input_ready);
        send_byte("a"); send_byte("b"); send_byte("c");
        data_ready=0; send_byte("d"); #100;
        if (!data_valid || data_out !== 32'h61626364 || input_ready)
            $fatal(1, "word not held under backpressure");
        #100; data_ready=1; wait(input_ready); #50; send_byte("e");
        if (message_length_bits !== 64'd40) $fatal(1, "bad length");
        supply_digest(); read_digest();
        if (words_seen != 2) $fatal(1, "bad word count");
        cs=0; #100; cs=1; #100;
        header(0); supply_digest(); read_digest();
        cs=0; #100;
        if (done) $fatal(1, "CS failed to clear transaction");
        $display("PASS: words, partial word, digest, empty message");
        $finish;
    end
    initial begin #1000000; $fatal(1, "timeout"); end
endmodule
