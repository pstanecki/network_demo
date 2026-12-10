`timescale 1ns/1ps

module udp_sha_app_tb;
    localparam logic [255:0] ROOT = 256'heff62ed56df832e40ee91fd20169a1b6c7cfdeb293cf4d8bc3283b857d813ccd;
    localparam logic [255:0] SIBLING_0 = 256'h874d6fa897bdd4b7aebc0bb1d761be5d87ad0d9fac5b2b23ba3e2948e4fd7cc6;
    localparam logic [255:0] SIBLING_1 = 256'hd408f9208250194ab157deb10ea7469d242d64649434bd64ca5ff952f18fbfa2;
    localparam logic [255:0] RAW_DIGEST = 256'h5a641dae866cede45f10e78fc7ecb0f9b95f77a054b66a6455f65241921c81f2;
    localparam logic [255:0] EMPTY_DIGEST = 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855;
    localparam logic [31:0] PEER_IP = 32'hc0a83201;
    localparam logic [15:0] PEER_PORT = 16'd40234, APP_PORT = 16'd5005;

    logic clk = 0, sha_clk = 0, reset = 1;
    logic [7:0] rx_data = 0;
    logic rx_valid = 0, rx_last = 0, rx_last_be = 0, rx_error = 0;
    logic [15:0] rx_length = 0;
    wire [31:0] rx_ip = PEER_IP;
    wire [15:0] rx_src_port = PEER_PORT, rx_dst_port = APP_PORT;
    wire rx_ready;
    logic tx_ready = 0;
    wire [7:0] tx_data;
    wire tx_valid, tx_last, tx_last_be;
    wire [15:0] tx_length, tx_src_port, tx_dst_port;
    wire [31:0] tx_ip;
    wire link_cs_n, link_sclk, target_done;
    wire [7:0] link_to_sha, link_from_sha;
    logic mask_ack = 0;
    wire link_done = target_done && !mask_ack;

    logic [7:0] request [0:333];
    logic [7:0] reply [0:47];
    logic [31:0] request_id = 0;

    always #12.5 clk = ~clk;
    always #17.5 sha_clk = ~sha_clk;

    udp_sha_app #(.MERKLE_ENABLED(1'b1), .MERKLE_DEPTH(2), .MERKLE_ROOT(ROOT)) app (.*);
    sha_link_target target (
        .clk(sha_clk), .n_rst(!reset), .link_cs_n(link_cs_n), .link_sclk(link_sclk),
        .link_to_sha(link_to_sha), .link_from_sha(link_from_sha), .link_done(target_done)
    );

    task automatic send_request(input logic [7:0] opcode, input int length);
        request_id++;
        {request[0], request[1], request[2], request[3]} = "NSHA";
        request[4] = 1;
        request[5] = opcode;
        {request[6], request[7], request[8], request[9]} = request_id;
        for (int i = 0; i < length; i++) begin
            @(negedge clk);
            rx_length = 16'(length);
            rx_data = request[i];
            rx_last = i == length-1;
            rx_last_be = rx_last;
            rx_valid = 1;
            do @(posedge clk); while (!rx_ready);
        end
        @(negedge clk);
        rx_valid = 0;
        rx_last = 0;
        rx_last_be = 0;
    endtask

    task automatic read_reply(input int length);
        logic [7:0] stalled_data;
        for (int i = 0; i < length; i++) begin
            do @(negedge clk); while (!tx_valid);
            stalled_data = tx_data;
            if (i % 5 == 0) begin
                @(negedge clk);
                if (!tx_valid || tx_data !== stalled_data)
                    $fatal(1, "Reply data changed under backpressure at byte %0d", i);
            end
            if (tx_length !== 16'(length) || tx_ip !== PEER_IP ||
                tx_src_port !== APP_PORT || tx_dst_port !== PEER_PORT ||
                tx_last !== (i == length-1) || tx_last_be !== tx_last)
                $fatal(1, "Incorrect UDP reply metadata");
            reply[i] = tx_data;
            tx_ready = 1;
            @(negedge clk);
            tx_ready = 0;
        end
        for (int i = 0; i < 10; i++)
            if (reply[i] !== (i == 5 ? request[i] | 8'h80 : request[i]))
                $fatal(1, "Incorrect reply header at byte %0d", i);
    endtask

    task automatic check_result(
        input logic [7:0] status, input logic [7:0] count,
        input logic [255:0] expected_digest, input bit check_digest
    );
        logic [255:0] digest;
        read_reply(48);
        for (int i = 0; i < 32; i++)
            digest[255-8*i -: 8] = reply[i+16];
        if (reply[10] !== status || reply[11] !== count ||
            {reply[12], reply[13], reply[14], reply[15]} == 0)
            $fatal(1, "Incorrect hash response status or counters");
        if (check_digest && digest !== expected_digest)
            $fatal(1, "Incorrect digest %h", digest);
    endtask

    initial begin
        repeat (5) @(negedge clk);
        reset = 0;

        {request[10], request[11]} = "OK";
        send_request(1, 12);
        read_reply(12);
        if ({reply[10], reply[11]} !== "OK")
            $fatal(1, "Echo payload changed");

        for (int i = 0; i < 256; i++)
            request[10+i] = 8'(i+74);
        send_request(2, 266);
        check_result(0, 1, RAW_DIGEST, 1);

        {request[10], request[11], request[12], request[13]} = 32'd2;
        for (int i = 0; i < 256; i++)
            request[14+i] = 8'(i+74);
        for (int i = 0; i < 32; i++) begin
            request[270+i] = SIBLING_0[255-8*i -: 8];
            request[302+i] = SIBLING_1[255-8*i -: 8];
        end
        send_request(4, 334);
        check_result(0, 3, ROOT, 1);

        request[100] ^= 8'h01;
        send_request(4, 334);
        check_result(1, 3, '0, 0);
        request[100] ^= 8'h01;

        request[13] = 3;
        send_request(4, 334);
        check_result(1, 3, '0, 0);

        request[13] = 4;
        send_request(4, 334);
        check_result(2, 0, '0, 1);

        request[13] = 2;
        send_request(4, 333);
        check_result(2, 0, '0, 1);

        mask_ack = 1;
        send_request(2, 10);
        check_result(3, 0, '0, 1);
        {request[10], request[11], request[12]} = "abc";
        send_request(2, 13);
        check_result(3, 0, '0, 1);
        mask_ack = 0;
        send_request(2, 10);
        check_result(0, 1, EMPTY_DIGEST, 1);

        $display("PASS: echo, multiblock SHA, Merkle verdicts, backpressure, and timeout recovery");
        $finish;
    end

    initial begin
        #3000000;
        $fatal(1, "UDP SHA application test timed out");
    end
endmodule
