-- ============================================================================
-- VHDL Concepts Demonstrated in this file:
--
--   ARRAY TYPE     `reg_array_t` is a custom array of 32 word_t elements.
--       Arrays can model register files, memories, and lookup tables.
--       Initializing with (others => (others => '0')) zeros every register.
--
--   ASYNCHRONOUS READ  The read data follows the read address in the same
--       cycle, without a clock edge. Block RAM cannot do that: its reads are
--       clocked. Small memories with an asynchronous read and a clocked write
--       map to *distributed RAM* instead, which uses the look-up tables (LUTs)
--       of the FPGA as storage. The array index is written directly in a
--       concurrent assignment, because synthesis recognizes the memory only in
--       this form; when the whole array is passed to a function, it builds the
--       register file from flip-flops and multiplexers instead.
--
--   RISING_EDGE write + bypass  The textbook (Harris & Harris) writes on the
--       falling edge so that the new value is visible to a same-cycle read.
--       This implementation writes on the rising edge instead, so that the
--       whole design uses a single clock edge and the write has a full clock
--       period. A combinational write-forwarding mux at each read port detects
--       a simultaneous read/write to the same address and bypasses the write
--       data directly, reproducing the same logical behaviour as the
--       falling-edge scheme. See docs/textbook_differences.md for more details.
--
--   SIGNAL vs VARIABLE  Signals (like `regs`) are scheduled updates that take
--       effect *after* the current simulation delta. Variables (inside
--       functions) update immediately within the sequential flow.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.core_pkg.all;

-- ============================================================================
-- Entity: regfile
-- Two-read/one-write RV32I register file with x0 hard-wired to zero.
-- Writes occur on the rising edge when `rd_write` is asserted. A same-cycle
-- write-forwarding bypass ensures that a read from the same address as an
-- active write returns the new data without an extra cycle of latency.
-- ============================================================================

entity regfile is
  port (
    clk      : in  std_logic;
    rs1_addr : in  std_logic_vector(4 downto 0);
    rs2_addr : in  std_logic_vector(4 downto 0);
    rd_addr  : in  std_logic_vector(4 downto 0);
    rd_data  : in  word_t;
    rd_write : in  std_logic;
    rs1_data : out word_t;
    rs2_data : out word_t
  );
end entity regfile;

architecture rtl of regfile is
  -- 32-entry XLEN register array with synchronous writes.
  type reg_array_t is array (31 downto 0) of word_t;
  signal regs : reg_array_t := (others => (others => '0'));

  -- Values read from the array, before the bypass.
  signal ram_rs1 : word_t;
  signal ram_rs2 : word_t;
  signal raddr1  : unsigned(4 downto 0) := (others => '0');
  signal raddr2  : unsigned(4 downto 0) := (others => '0');
begin

  -- Write-back stage: register file captures rd on the rising edge.
  -- Purpose: Synchronous write port. Entry 0 is never written, so it keeps its
  -- initial value of zero and x0 needs no extra logic on the read side.
  -- Same-cycle read-after-write is handled by the bypass mux below.
  p_reg_write : process(clk)
  begin
    if rising_edge(clk) then
      if rd_write = '1'
         -- synthesis translate_off
         and addr_valid(rd_addr)
         -- synthesis translate_on
         and rd_addr /= "00000" then
        regs(to_integer(unsigned(rd_addr))) <= rd_data;
      end if;
    end if;
  end process p_reg_write;

  -- Asynchronous read ports. In simulation, an address with X/U/Z bits reads
  -- entry 0, which is zero.
  raddr1 <= unsigned(rs1_addr)
            -- synthesis translate_off
            when addr_valid(rs1_addr) else (others => '0')
            -- synthesis translate_on
            ;
  raddr2 <= unsigned(rs2_addr)
            -- synthesis translate_off
            when addr_valid(rs2_addr) else (others => '0')
            -- synthesis translate_on
            ;
  ram_rs1 <= regs(to_integer(raddr1));
  ram_rs2 <= regs(to_integer(raddr2));

  -- Write-forwarding bypass.
  -- When the W stage writes the same register that D reads in the same cycle,
  -- the rising-edge write has not yet updated `regs`. The bypass mux detects
  -- this condition and forwards `rd_data` directly, giving the same result as
  -- the textbook's falling-edge write without requiring a half-cycle timing
  -- path or dual-edge clocking. A write to x0 is ignored, so it is never
  -- forwarded.
  rs1_data <= rd_data when (rd_write = '1' and rs1_addr = rd_addr and rs1_addr /= "00000")
              else ram_rs1;
  rs2_data <= rd_data when (rd_write = '1' and rs2_addr = rd_addr and rs2_addr /= "00000")
              else ram_rs2;

end architecture rtl;
