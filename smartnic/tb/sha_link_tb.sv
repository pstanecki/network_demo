`timescale 1ns/1ps

module sha_link_tb;
    logic clk = 0, sha_clk = 0, n_rst = 0;
    logic [15:0] command_length = 0;
    logic command_valid = 0, message_valid = 0, result_ready = 0;
    logic [7:0] message_data = 0;
    wire command_ready, message_ready, result_valid, result_error;
    wire [255:0] result_digest;

    wire link_cs_n, link_sclk, target_done;
    wire [7:0] link_to_sha, link_from_sha;
    logic mask_ack = 0, pulse_ack = 0;
    wire link_done = (target_done && !mask_ack) || pulse_ack;

    always #12.5 clk = ~clk;
    always #17.5 sha_clk = ~sha_clk;

    sha_link_master #(.LINK_TIMEOUT_CYCLES(512)) master (.*);
    sha_link_target target (
        .clk(sha_clk),
        .n_rst(n_rst),
        .link_cs_n(link_cs_n),
        .link_sclk(link_sclk),
        .link_to_sha(link_to_sha),
        .link_from_sha(link_from_sha),
        .link_done(target_done)
    );

    task automatic start_request(input logic [15:0] length);
        @(negedge clk);
        command_length = length;
        command_valid = 1;
        do @(posedge clk); while (!command_ready);
        @(negedge clk);
        command_valid = 0;
    endtask

    task automatic send_byte(input logic [7:0] value);
        @(negedge clk);
        message_data = value;
        message_valid = 1;
        do @(posedge clk); while (!message_ready);
        @(negedge clk);
        message_valid = 0;
    endtask

    task automatic read_result(input bit expect_error, output logic [255:0] digest);
        do @(negedge clk); while (!result_valid);
        digest = result_digest;
        repeat (5) begin
            @(negedge clk);
            if (!result_valid || result_error !== expect_error || result_digest !== digest
                || !link_cs_n || link_sclk)
                $fatal(1, "unstable result, unexpected status, or link not idle");
        end
        result_ready = 1;
        @(negedge clk);
        result_ready = 0;
    endtask

    localparam logic [191:0] TELEMETRY = {80'h4e534841010312345678, "demo telemetry"};
    logic [255:0] digest, inner_digest;

    initial begin
        repeat (5) @(negedge clk);
        n_rst = 1;

        start_request(16'd3);
        send_byte("a");
        repeat (40) @(negedge clk);
        send_byte("b");
        send_byte("c");
        // Inject a short false ACK while the target is computing the digest.
        wait (target_done);
        wait (!target_done);
        wait (link_sclk);
        @(negedge clk);
        pulse_ack = 1;
        @(negedge clk);
        pulse_ack = 0;
        repeat (5) @(negedge clk);
        if (!link_sclk || target_done)
            $fatal(1, "master advanced on a short false ACK");
        read_result(0, digest);
        if (digest !== 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad)
            $fatal(1, "incorrect SHA-256 for abc: %h", digest);

        start_request(16'd300);
        for (int i = 0; i < 300; i++)
            send_byte(8'(i));
        read_result(0, digest);
        if (digest !== 256'h7728ae2f2c36e2aaafbe79ca14c87ae2f89e7c88c4390ecbbf82dce88706958d)
            $fatal(1, "incorrect SHA-256 for 300-byte request: %h", digest);

        // First SHA call for HMAC with twenty 0x0b key bytes.
        start_request(16'd88);
        for (int i = 0; i < 64; i++)
            send_byte((i < 20 ? 8'h0b : 8'h00) ^ 8'h36);
        for (int i = 0; i < 24; i++)
            send_byte(TELEMETRY[191 - 8*i -: 8]);
        read_result(0, inner_digest);

        // Second SHA call. Compare the result to Python's HMAC.
        start_request(16'd96);
        for (int i = 0; i < 64; i++)
            send_byte((i < 20 ? 8'h0b : 8'h00) ^ 8'h5c);
        for (int i = 0; i < 32; i++)
            send_byte(inner_digest[255 - 8*i -: 8]);
        read_result(0, digest);
        if (digest !== 256'ha05429c1d40237c8b5583e99244a82f71ee52c0e0fa22248d117e3b1fda75ed9)
            $fatal(1, "incorrect HMAC-SHA-256 for demo telemetry: %h", digest);

        // Lose an acknowledgement partway through a write. Dropping CS must
        // reset the target so the following command can succeed.
        start_request(16'd5);
        send_byte("a");
        wait (message_ready);
        @(negedge clk);
        mask_ack = 1;
        send_byte("b");
        read_result(1, digest);
        if (digest !== '0)
            $fatal(1, "link error returned a digest");
        mask_ack = 0;

        start_request(16'd0);
        read_result(0, digest);
        if (digest !== 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855)
            $fatal(1, "incorrect SHA-256 after recovering from timeout: %h", digest);

        $display("PASS: SHA link digests, false ACK rejection, two-request HMAC, timeout and recovery");
        $finish;
    end

    initial begin
        #600000;
        $fatal(1, "SHA link test timed out");
    end
endmodule
