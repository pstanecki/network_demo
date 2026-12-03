`timescale 1ns/1ps
module tb;
reg clk=0,nrst=0,en=0;
reg [33:0] gpio_in=0;
wire [33:0] gpio_out,gpio_oeb;
wire [31:0] dft_rdata;
team_03 dut(.clk(clk),.nrst(nrst),.en(en),.dft_wdata(32'h12345678),.dft_rdata(dft_rdata),.gpio_in(gpio_in),.gpio_out(gpio_out),.gpio_oeb(gpio_oeb));
always #5 clk=~clk;
task send_byte(input [7:0] b);
 begin @(negedge clk); gpio_in[10:3]=b; gpio_in[19]=1; do @(posedge clk); while (!gpio_out[20]); @(negedge clk); gpio_in[19]=0; end
endtask
task check_digest(input [255:0] expected);
 reg [255:0] got;
 begin got=0; @(negedge clk); gpio_in[22]=1; for(integer i=0;i<32;i=i+1) begin do @(posedge clk); while (!gpio_out[21]); got={got[247:0],gpio_out[18:11]}; end @(negedge clk); gpio_in[22]=0; if(got !== expected) $fatal(1,"digest %h expected %h",got,expected); end
endtask
initial begin
 #20; @(negedge clk); nrst=1; en=1; #1;
 if(gpio_oeb[2:0]!==3'b111 || dft_rdata!==32'h12345678 || gpio_oeb[10:3]!==8'hff || gpio_oeb[18:11]!==0 || gpio_oeb[20]!==0 || gpio_oeb[21]!==0 || gpio_oeb[19]!==1 || gpio_oeb[22]!==1) $fatal(1,"pin setup");
 send_byte(0);send_byte(3);send_byte("a");send_byte("b");send_byte("c");
 check_digest(256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);
 send_byte(0);send_byte(65);for(integer i=0;i<65;i=i+1)send_byte("a");
 check_digest(256'h635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0);
 send_byte(0);send_byte(0);check_digest(256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855);
 @(negedge clk); en=0; #1; if(gpio_oeb!=={34{1'b1}}) $fatal(1,"disable");
 $display("PASS: GPIO transactions abc, 65-byte multiblock, empty; DFT and enable");$finish;
end
initial begin #100000; $fatal(1,"timeout");end
endmodule
