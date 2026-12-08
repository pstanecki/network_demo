`timescale 1ns/1ps

// Drive the same request bytes a physical bus adapter will send.
module t03_spi_interface_tb;
    logic clk = 0, n_rst = 0;
    logic [7:0] input_byte = 0;
    logic input_valid = 0, output_ready = 0;
    wire [7:0] output_byte;
    wire input_ready, output_valid;

    sha_byte_endpoint dut (.*);
    always #12.5 clk = ~clk;

    task automatic send_byte(input logic [7:0] data);
        @(negedge clk);
        input_byte = data;
        input_valid = 1;
        do @(posedge clk); while (!input_ready);
        @(negedge clk);
        input_valid = 0;
    endtask

    task automatic send_length(input logic [15:0] length);
        send_byte(length[15:8]);
        send_byte(length[7:0]);
    endtask

    task automatic read_digest(output logic [255:0] digest);
        logic [7:0] first_byte;

        do @(negedge clk); while (!output_valid);
        first_byte = output_byte;
        repeat (4) begin
            @(negedge clk);
            if (!output_valid || output_byte !== first_byte)
                $fatal(1, "digest byte changed while the reader was stalled");
        end
        output_ready = 1;
        for (int i = 0; i < 32; i++) begin
            @(posedge clk);
            if (!output_valid)
                $fatal(1, "digest ended at byte %0d", i);
            digest[255 - 8*i -: 8] = output_byte;
        end
        @(negedge clk);
        if (output_valid)
            $fatal(1, "digest exceeded 32 bytes");
        output_ready = 0;
    endtask

    localparam logic [191:0] TELEMETRY = {80'h4e534841010312345678, "demo telemetry"};
    logic [255:0] digest, inner_digest;

    initial begin
        repeat (2) @(negedge clk);
        n_rst = 1;

        send_length(16'd3);
        send_byte("a");
        send_byte("b");
        send_byte("c");
        read_digest(digest);
        if (digest !== 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad)
            $fatal(1, "incorrect SHA-256 for abc: %h", digest);

        send_length(16'd0);
        read_digest(digest);
        if (digest !== 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855)
            $fatal(1, "incorrect SHA-256 for empty request: %h", digest);

        // Exercise a nonzero high length byte, multiple SHA blocks and all 256 byte values.
        send_length(16'd300);
        for (int i = 0; i < 300; i++)
            send_byte(8'(i));
        read_digest(digest);
        if (digest !== 256'h7728ae2f2c36e2aaafbe79ca14c87ae2f89e7c88c4390ecbbf82dce88706958d)
            $fatal(1, "incorrect SHA-256 for 300-byte request: %h", digest);

        // Act as the future HMAC controller using the Python demo's 20-byte key.
        send_length(16'd88);
        for (int i = 0; i < 64; i++)
            send_byte((i < 20 ? 8'h0b : 8'h00) ^ 8'h36);
        for (int i = 0; i < 24; i++)
            send_byte(TELEMETRY[191 - 8*i -: 8]);
        read_digest(inner_digest);

        send_length(16'd96);
        for (int i = 0; i < 64; i++)
            send_byte((i < 20 ? 8'h0b : 8'h00) ^ 8'h5c);
        for (int i = 0; i < 32; i++)
            send_byte(inner_digest[255 - 8*i -: 8]);
        read_digest(digest);
        if (digest !== 256'ha05429c1d40237c8b5583e99244a82f71ee52c0e0fa22248d117e3b1fda75ed9)
            $fatal(1, "incorrect HMAC-SHA-256 for demo telemetry: %h", digest);

        $display("PASS: byte endpoint SHA-256 and two-request HMAC match Python vectors");
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "byte endpoint test timed out");
    end
endmodule
