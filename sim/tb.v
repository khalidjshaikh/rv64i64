`timescale 1ns / 1ps
//
// Self-checking testbench for the rv64i64 SoC.
//
// Plusargs:
//   +prog=<file>     byte image (two hex digits per line), required
//   +log=<file>      console log written by the program's MMIO stores
//   +dump=<file>     final memory image, one hex byte per line
//   +maxcycles=<n>   abort after n clock cycles (default 200000)
//   +vcd             dump waves to build/tb.vcd
//
// The memory image is loaded hierarchically because the RAM has no
// synthesised initial contents (it stays a plain memory in the netlist).
//
`timescale 1ns / 1ps

module tb;

    parameter MEM_BYTES = 16384;

    reg clk = 1'b0;
    reg rst = 1'b1;

    wire        halt;
    wire        io_we;
    wire [63:0] io_wdata;

    soc #(
        .MEM_BYTES (MEM_BYTES)
    ) dut (
        .clk      (clk),
        .rst      (rst),
        .halt     (halt),
        .io_we    (io_we),
        .io_wdata (io_wdata)
    );

    always #5 clk = ~clk;

    integer      prog_fd, log_fd, dump_fd;
    integer      cycles, max_cycles, loaded, i;
    reg [1023:0] prog_file, log_file, dump_file;
    reg [7:0]    b;

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("build/tb.vcd");
            $dumpvars(0, tb);
        end
    end

    initial begin
        cycles     = 0;
        max_cycles = 200000;

        if (!$value$plusargs("prog=%s", prog_file))
            $fatal(1, "tb: +prog=<image> is required");
        if (!$value$plusargs("log=%s", log_file))
            log_file = "out.log";
        if (!$value$plusargs("dump=%s", dump_file))
            dump_file = "out.mem";
        if (!$value$plusargs("maxcycles=%d", max_cycles))
            max_cycles = 200000;

        // Let any other initial blocks settle, then load the image.
        #1;
        for (i = 0; i < MEM_BYTES; i = i + 1)
            dut.u_mem.m[i] = 8'h00;

        prog_fd = $fopen(prog_file, "r");
        if (prog_fd == 0)
            $fatal(1, "tb: cannot open image %0s", prog_file);

        loaded = 0;
        while ($fscanf(prog_fd, "%h", b) == 1) begin
            if (loaded < MEM_BYTES)
                dut.u_mem.m[loaded] = b;
            loaded = loaded + 1;
        end
        $fclose(prog_fd);

        if (loaded > MEM_BYTES)
            $fatal(1, "tb: image is %0d bytes, memory is %0d", loaded, MEM_BYTES);

        log_fd = $fopen(log_file, "w");
        if (log_fd == 0)
            $fatal(1, "tb: cannot open log %0s", log_file);
        dump_fd = $fopen(dump_file, "w");
        if (dump_fd == 0)
            $fatal(1, "tb: cannot open dump %0s", dump_file);

        $display("tb: loaded %0d bytes from %0s", loaded, prog_file);

        // Hold reset for four clocks, release on a falling edge.
        rst = 1'b1;
        repeat (4) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
    end

    // Console writes and termination.
    always @(posedge clk) begin
        if (!rst) begin
            cycles <= cycles + 1;

            if (io_we)
                $fdisplay(log_fd, "%016x", io_wdata);

            if (cycles > max_cycles) begin
                $display("tb: TIMEOUT after %0d cycles", cycles);
                $fclose(log_fd);
                $fatal(1, "tb: program did not halt");
            end

            if (halt) begin
                @(negedge clk);
                for (i = 0; i < MEM_BYTES; i = i + 1)
                    $fdisplay(dump_fd, "%02x", dut.u_mem.m[i]);
                $fclose(log_fd);
                $fclose(dump_fd);
                $display("tb: HALT after %0d cycles", cycles);
                $finish;
            end
        end
    end

endmodule
